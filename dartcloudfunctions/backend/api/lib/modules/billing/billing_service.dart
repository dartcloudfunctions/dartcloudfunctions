import 'dart:async';

import 'package:dart_stripe_module/dart_stripe_module.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/billing/billing_product_markers.dart';
import 'package:dartcloudfunctions_api/modules/billing/subscription_snapshot_reconciler.dart';
import 'package:dartcloudfunctions_api/modules/billing/subscription_lifecycle_service.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:platform_billing_core/platform_billing_core.dart';

class BillingService {
  final LOGGING.Logger _logger = LOGGING.Logger('BillingService');
  final AppConfiguration _cfg;
  final TenantRepository _tenantRepo;
  final PostgresPool _pool;
  final BillingLifecycleService _lifecycleService;
  late final InternalSaasBillingService _billingService;
  late final SubscriptionSnapshotReconciler _subscriptionReconciler;

  BillingService(
    this._cfg,
    this._tenantRepo,
    this._pool,
    this._lifecycleService,
  ) {
    final stripeConfig = StripeConfig(
      secretKey: _cfg.stripeSecretKey,
      publishableKey: _cfg.stripePublishableKey,
      webhookSecret: _cfg.stripeWebhookSecret,
    );

    _billingService = InternalSaasBillingService.fromConfig(stripeConfig);
    _subscriptionReconciler = SubscriptionSnapshotReconciler(
      tenantRepository: _tenantRepo,
      stripeGet: (path, {queryParams}) {
        return _billingService.stripeApiService.get(
          path,
          queryParams: queryParams,
        );
      },
      standardPriceId: _cfg.stripePriceStandardAnnual,
      enhancedPriceId: _cfg.stripePriceEnhancedAnnual,
      enterprisePriceId: _cfg.stripePriceEnterpriseAnnual,
      logger: _logger,
    );
  }

  Future<void> handleWebhookEvent(
    String payload,
    String signatureHeader,
  ) async {
    final runtime = await _createPlatformBillingRuntime();
    late final Map<String, dynamic> event;

    try {
      event = runtime.gateway.constructVerifiedWebhookEvent(
        payload,
        signatureHeader,
      );
    } catch (e) {
      _logger.warning('Webhook signature verification failed: $e');
      throw Exception('WebhookException: Invalid signature');
    }

    try {
      final eventId = event['id'] as String? ?? 'unknown';
      final type = event['type'] as String? ?? 'unknown';
      final data = _mapValue(_mapValue(event['data'])['object']);
      if (!isDartCloudFunctionsBillingEvent(data)) {
        _logger.info('Ignoring foreign product webhook: $type (ID: $eventId)');
        return;
      }
      final result = await runtime.service.processWebhookEvent(event);

      _logger.info(
        'Webhook ${result.status}: $type (ID: $eventId, tenant: ${result.tenantId ?? "unknown"})',
      );

      switch (type) {
        case 'checkout.session.completed':
          await _runNonCriticalWebhookSideEffect(() async {
            final context = await runtime.gateway.resolveWebhookContext(event);
            await _onCheckoutCompleted(data, context);
          });
          break;
        case 'invoice.payment_succeeded':
          await _runNonCriticalWebhookSideEffect(() async {
            await _onPaymentSucceeded(data);
          });
          break;
        case 'invoice.payment_failed':
          await _runNonCriticalWebhookSideEffect(() async {
            final context = await runtime.gateway.resolveWebhookContext(event);
            await _onPaymentFailed(data, context);
          });
          break;
        case 'charge.failed':
          await _runNonCriticalWebhookSideEffect(() async {
            await _onChargeFailed(data);
          });
          break;
        case 'charge.succeeded':
          _logger.info('Charge succeeded: ${data['id']}');
          break;
        case 'customer.created':
          _logger.info('Customer created: ${data['id']}');
          break;
        case 'customer.updated':
          _logger.info('Customer updated: ${data['id']}');
          break;
        case 'payment_intent.created':
          _logger.info('Payment intent created: ${data['id']}');
          break;
        case 'payment_intent.succeeded':
          _logger.info('Payment intent succeeded: ${data['id']}');
          break;
        case 'payment_intent.payment_failed':
          _logger.info('Payment intent failed: ${data['id']}');
          break;
        case 'payment_method.attached':
          _logger.info('Payment method attached: ${data['id']}');
          break;
        default:
          if (result.status == 'ignored') {
            _logger.info('Unhandled event type: $type (ID: $eventId)');
          }
      }
    } catch (e, st) {
      _logger.severe('Webhook processing failed: $e', e, st);
      rethrow;
    }
  }

  Future<String> createSubscriptionCheckout({
    required String tenantId,
    required String planId,
    required String successUrl,
    required String cancelUrl,
    String? customerId,
    String? referralId,
  }) async {
    final normalizedPlanId = planId.toLowerCase().trim();
    if (normalizedPlanId == 'sandbox') {
      final tenant = await _tenantRepo.getTenantById(tenantId);
      if (tenant == null) throw Exception('Tenant not found');

      final currentSubscription = tenant.subscription;
      if (currentSubscription != null &&
          currentSubscription.isActive &&
          currentSubscription.plan != SubscriptionTier.sandbox) {
        throw StateError(
          'Sandbox activation is not allowed for tenants with an active '
          '${currentSubscription.plan.name} subscription.',
        );
      }

      await _tenantRepo.updateSubscription(
        tenantId: tenantId,
        billingCycle: BillingCycle.annual,
        externalId: null,
        plan: SubscriptionTier.sandbox,
        status: SubscriptionStatus.active,
      );
      return '';
    }

    final price = _priceForPlan(normalizedPlanId);
    final tenant = await _tenantRepo.getTenantById(tenantId);
    if (tenant == null) throw Exception('Tenant not found');

    final stripeCustomerId = await _getOrCreateCustomerId(
      tenantId,
      tenant.primaryEmail,
      tenant.name,
      customerId: customerId,
    );

    final existingSubscription = await _findManageableStripeSubscription(
      customerId: stripeCustomerId,
      tenantSubscriptionId: tenant.subscription?.externalId,
      productKey: dartCloudFunctionsProductKey,
      allowedPriceIds: _paidPlanPriceIds,
    );
    if (existingSubscription != null) {
      _logger.info(
        'Tenant $tenantId already has a Stripe subscription; sending targeted plan-change flow to billing portal.',
      );
      final flowData = _buildSubscriptionUpdateConfirmFlow(
        subscription: existingSubscription,
        targetPrice: price,
        returnUrl: successUrl,
      );
      if (flowData == null) {
        _logger.warning(
          'Unable to build targeted Stripe portal flow for tenant $tenantId; falling back to generic billing portal.',
        );
      } else {
        try {
          return await _createPortalSessionForCustomer(
            customerId: stripeCustomerId,
            returnUrl: successUrl,
            flowData: flowData,
          );
        } catch (e, st) {
          _logger.warning(
            'Targeted Stripe portal plan-change flow failed for tenant '
            '$tenantId; falling back to generic billing portal: $e',
          );
          _logger.fine('$st');
        }
      }
      return _createPortalSessionForCustomer(
        customerId: stripeCustomerId,
        returnUrl: successUrl,
      );
    }

    final session = await _billingService.createSubscriptionCheckout(
      SubscriptionCheckoutOptions(
        customerId: stripeCustomerId,
        customerEmail: tenant.primaryEmail,
        customerName: tenant.name,
        clientReferenceId: tenantId,
        successUrl: successUrl,
        cancelUrl: cancelUrl,
        context: CheckoutContext(
          tenantId: tenantId,
          planId: normalizedPlanId,
          billingCycle: BillingCycle.annual.name,
          referralId: eligibleReferralId(referralId, tenant.primaryEmail),
          customerReference: stripeCustomerId,
        ),
        metadata: dartCloudFunctionsCheckoutMetadata,
        subscriptionData: {'metadata': dartCloudFunctionsCheckoutMetadata},
        lineItems: [
          {'price': price, 'quantity': 1},
        ],
        allowPromotionCodes: true,
      ),
    );

    if (_hasText(session.customerId)) {
      await _tenantRepo.updateStripeCustomerId(
        tenantId: tenantId,
        customerId: session.customerId!,
        customerName: tenant.name,
      );
    }

    return session.url;
  }

  Future<String> createPaymentCheckout({
    required String tenantId,
    required String productId,
    required int amount,
    required String successUrl,
    required String cancelUrl,
    String? customerId,
    String? referralId,
  }) async {
    final tenant = await _tenantRepo.getTenantById(tenantId);
    if (tenant == null) throw Exception('Tenant not found');

    final stripeCustomerId = await _getOrCreateCustomerId(
      tenantId,
      tenant.primaryEmail,
      tenant.name,
      customerId: customerId,
    );

    final metadata = <String, String>{
      ...dartCloudFunctionsCheckoutMetadata,
      'tenant_id': tenantId,
      'type': 'one_time_payment',
    };

    if (referralId != null && referralId.isNotEmpty) {
      metadata['promotekit_referral'] = referralId;
    }

    final session = await _billingService.checkoutService.createPaymentSession(
      customerId: stripeCustomerId,
      successUrl: successUrl,
      cancelUrl: cancelUrl,
      lineItems: [
        {
          'price_data': {
            'currency': 'usd',
            'product_data': {'name': productId},
            'unit_amount': amount,
          },
          'quantity': 1,
        },
      ],
      metadata: metadata,
      allowPromotionCodes: true,
    );

    return session.url;
  }

  Future<String> createPortalSession({
    required String tenantId,
    required String returnUrl,
  }) async {
    final tenant = await _tenantRepo.getTenantById(tenantId);
    if (tenant == null) throw Exception('Tenant not found');

    if (tenant.subscription?.plan == SubscriptionTier.sandbox) {
      throw StateError('Sandbox plan cannot access billing portal');
    }

    final customerId = await _findExistingCustomerId(
      tenantId,
      tenant.primaryEmail,
      tenant.name,
    );
    if (!_hasText(customerId)) {
      throw StateError('No Stripe customer for this tenant');
    }

    return _createPortalSessionForCustomer(
      customerId: customerId!,
      returnUrl: returnUrl,
    );
  }

  Future<String> _createPortalSessionForCustomer({
    required String customerId,
    required String returnUrl,
    Map<String, dynamic>? flowData,
  }) async {
    final session = await _billingService.createPortalSession(
      customerId: customerId,
      returnUrl: returnUrl,
      flowData: flowData,
    );
    return session.url;
  }

  Future<Map<String, dynamic>> getSubscriptionDetails(String tenantId) async {
    var tenant = await _tenantRepo.getTenantById(tenantId);
    if (tenant == null) throw Exception('Tenant not found');
    tenant = await _subscriptionReconciler.reconcile(tenant);

    return {
      'subscription': tenant.subscription?.plan.name,
      'status': tenant.subscription?.status.name,
      'billingCycle': tenant.subscription?.billingCycle.name,
      'externalId': tenant.subscription?.externalId,
      'canceledAt': tenant.subscription?.canceledAt?.toIso8601String(),
      'entitlement': DcfEntitlementService.resolve(
        tenantId: tenantId,
        planType: tenant.subscription?.plan.name ?? 'none',
      ).toJson(),
    };
  }

  Future<Map<String, dynamic>> getDowngradePreview({
    required String tenantId,
    required String targetPlan,
  }) {
    return _lifecycleService.buildDowngradePreview(
      tenantId: tenantId,
      targetPlan: targetPlan,
    );
  }

  Future<Map<String, dynamic>> enforceConfirmedDowngrade({
    required String tenantId,
    required String targetPlan,
  }) {
    return _lifecycleService.enforceConfirmedDowngrade(
      tenantId: tenantId,
      targetPlan: targetPlan,
    );
  }

  Future<String> _getOrCreateCustomerId(
    String tenantId,
    String email,
    String name, {
    String? customerId,
  }) async {
    final tenant = await _tenantRepo.getTenantById(tenantId);
    final customer = await _billingService.resolveCustomer(
      candidateCustomerIds: [customerId, tenant?.stripeCustomerId],
      customerEmail: email,
      customerName: name,
      metadata: {'tenant_id': tenantId},
      requestOptions: StripeRequestOptions(
        idempotencyKey: 'customer-$tenantId',
      ),
    );
    final newId = customer.id;
    await _tenantRepo.updateStripeCustomerId(
      tenantId: tenantId,
      customerId: newId,
      customerName: name,
    );
    return newId;
  }

  Future<String?> _findExistingCustomerId(
    String tenantId,
    String email,
    String name, {
    String? customerId,
  }) async {
    final tenant = await _tenantRepo.getTenantById(tenantId);
    final customer = await _billingService.findCustomer(
      candidateCustomerIds: [customerId, tenant?.stripeCustomerId],
      customerEmail: email,
      requestOptions: StripeRequestOptions(
        idempotencyKey: 'customer-$tenantId',
      ),
    );

    final resolvedCustomerId = _stringValue(customer?.id);
    if (_hasText(resolvedCustomerId) &&
        tenant?.stripeCustomerId != resolvedCustomerId) {
      await _tenantRepo.updateStripeCustomerId(
        tenantId: tenantId,
        customerId: resolvedCustomerId!,
        customerName: name,
      );
    }

    return resolvedCustomerId;
  }

  Future<Map<String, dynamic>?> _findManageableStripeSubscription({
    required String customerId,
    String? tenantSubscriptionId,
    String productKey = dartCloudFunctionsProductKey,
    Set<String>? allowedPriceIds,
  }) async {
    try {
      final response = await _billingService.stripeApiService.get(
        'subscriptions',
        queryParams: {
          'customer': customerId,
          'status': 'all',
          'limit': 100,
          'expand[]': 'data.items.data.price.product',
        },
      );

      final subscriptions = response['data'];
      if (subscriptions is! List) {
        return null;
      }

      for (final subscription in subscriptions) {
        final subscriptionMap = _mapValue(subscription);
        final status = _stringValue(subscriptionMap['status']);
        if (!_isManageableStripeSubscriptionStatus(status)) {
          continue;
        }

        final belongsToThisProduct = isDartCloudFunctionsStripeSubscription(
          subscriptionMap,
          tenantSubscriptionId: tenantSubscriptionId,
          productKey: productKey,
        );
        if (!belongsToThisProduct) {
          _logger.info(
            'Ignoring existing Stripe subscription ${subscriptionMap['id']} because it is not marked for $productKey.',
          );
          continue;
        }

        if (!_usesAllowedSubscriptionPrice(
          subscriptionMap,
          allowedPriceIds: allowedPriceIds,
        )) {
          _logger.info(
            'Ignoring existing Stripe subscription ${subscriptionMap['id']} for $productKey because its price is not a configured paid plan price.',
          );
          continue;
        }

        return subscriptionMap;
      }
    } catch (e) {
      _logger.warning('Unable to inspect existing Stripe subscriptions: $e');
    }

    return null;
  }

  Set<String> get _paidPlanPriceIds => {
    _cfg.stripePriceStandardAnnual,
    _cfg.stripePriceEnhancedAnnual,
  }.where(_hasText).toSet();

  bool _usesAllowedSubscriptionPrice(
    Map<String, dynamic> subscription, {
    Set<String>? allowedPriceIds,
  }) {
    if (allowedPriceIds == null || allowedPriceIds.isEmpty) {
      return true;
    }

    final items = _mapValue(subscription['items'])['data'];
    if (items is! List || items.isEmpty) {
      return false;
    }

    for (final item in items) {
      final itemMap = _mapValue(item);
      final priceId = _firstNonEmpty([
        _stringValue(_mapValue(itemMap['price'])['id']),
        _stringValue(_mapValue(itemMap['plan'])['id']),
      ]);
      if (_hasText(priceId) && allowedPriceIds.contains(priceId)) {
        return true;
      }
    }

    return false;
  }

  Map<String, dynamic>? _buildSubscriptionUpdateConfirmFlow({
    required Map<String, dynamic> subscription,
    required String targetPrice,
    required String returnUrl,
  }) {
    final subscriptionId = _stringValue(subscription['id']);
    final items = _mapValue(subscription['items'])['data'];
    if (!_hasText(subscriptionId) || items is! List || items.length != 1) {
      return null;
    }

    final item = _mapValue(items.single);
    final itemId = _stringValue(item['id']);
    if (!_hasText(itemId)) {
      return null;
    }

    final quantity = item['quantity'];
    // The target price must be enabled in the Stripe portal configuration.
    return {
      'type': 'subscription_update_confirm',
      'subscription_update_confirm': {
        'subscription': subscriptionId,
        'items': [
          {
            'id': itemId,
            'price': targetPrice,
            if (quantity is int && quantity > 0) 'quantity': quantity,
          },
        ],
      },
      'after_completion': {
        'type': 'redirect',
        'redirect': {'return_url': returnUrl},
      },
    };
  }

  bool _isManageableStripeSubscriptionStatus(String? status) {
    switch (status?.toLowerCase().replaceAll('_', '')) {
      case 'active':
      case 'trialing':
      case 'pastdue':
      case 'unpaid':
      case 'paused':
        return true;
      default:
        return false;
    }
  }

  String _priceForPlan(String plan) {
    switch (plan.toLowerCase()) {
      case 'standard':
        return _cfg.stripePriceStandardAnnual;
      case 'enhanced':
        return _cfg.stripePriceEnhancedAnnual;
      case 'enterprise':
        throw ArgumentError(
          'Enterprise is a contract-led plan. Use the Enterprise inquiry form.',
        );
      default:
        throw ArgumentError('Invalid plan: $plan');
    }
  }

  Future<void> _onCheckoutCompleted(
    Map<String, dynamic> _,
    WebhookContext context,
  ) async {
    if (!_hasText(context.tenantId)) {
      _logger.warning(
        'Checkout completion side effects skipped because tenant context is missing.',
      );
      return;
    }

    if (_hasText(context.referralId)) {
      _logger.info(
        'Referral tracked: ${context.referralId} for tenant: ${context.tenantId}',
      );
    }
  }

  Future<void> _onPaymentSucceeded(Map<String, dynamic> invoice) async {
    final metadata = _mapValue(invoice['metadata']);
    final promoCode = _stringValue(metadata['promo_code']);
    final customerId = _stringValue(invoice['customer']);

    _logger.info('Payment succeeded for customer: $customerId');

    if (_hasText(promoCode)) {
      _logger.info('Payment included promo code: $promoCode');
    }
  }

  Future<void> _onPaymentFailed(
    Map<String, dynamic> invoice,
    WebhookContext context,
  ) async {
    final tenantId =
        context.tenantId ??
        await _tenantIdFromCustomer(_stringValue(invoice['customer']));
    final customerId = _stringValue(invoice['customer']);

    _logger.warning('Payment failed for customer: $customerId');

    if (_hasText(tenantId)) {
      await _tenantRepo.updateSubscriptionStatus(
        tenantId: tenantId!,
        status: SubscriptionStatus.pastDue,
      );
      _logger.info('Tenant marked past due: $tenantId');
    }
  }

  Future<void> _onChargeFailed(Map<String, dynamic> charge) async {
    final customerId = _stringValue(charge['customer']);
    final failureMessage = _stringValue(charge['failure_message']);
    final failureCode = _stringValue(charge['failure_code']);
    final amount = charge['amount'] as int?;

    _logger.warning(
      'Charge failed: customer=$customerId, code=$failureCode, '
      'message=$failureMessage, amount=${amount != null ? amount / 100 : "unknown"}',
    );
  }

  Future<WebhookContext> _resolveWebhookContext(
    Map<String, dynamic> event,
  ) async {
    WebhookContext context;

    try {
      context = await _billingService.resolveWebhookContext(event);
    } catch (e, st) {
      _logger.warning(
        'Webhook context resolution failed, falling back to raw payload parsing: $e',
      );
      _logger.fine('$st');
      context = _buildRawWebhookContext(event);
    }

    final rawObject = context.rawObject;
    final metadata = <String, String>{
      ..._extractMetadata(rawObject),
      ...context.metadata,
    };

    final clientReferenceId = _stringValue(rawObject['client_reference_id']);
    if (!_hasText(metadata[CheckoutContext.tenantIdKey]) &&
        _hasText(clientReferenceId)) {
      metadata[CheckoutContext.tenantIdKey] = clientReferenceId!;
    }

    final subscriptionId = _resolveSubscriptionId(rawObject, context);
    final hydratedSubscription = await _fetchSubscription(subscriptionId);
    if (hydratedSubscription.isNotEmpty) {
      metadata.addAll(_extractMetadata(hydratedSubscription));
    }

    final customerId = _firstNonEmpty([
      context.customerId,
      _stringValue(rawObject['customer']),
      _stringValue(hydratedSubscription['customer']),
    ]);

    if (!_hasText(metadata[CheckoutContext.tenantIdKey]) &&
        _hasText(customerId)) {
      final tenant = await _tenantRepo.getTenantByStripeCustomerId(customerId!);
      if (tenant != null) {
        metadata[CheckoutContext.tenantIdKey] = tenant.id;
      }
    }

    final planId = _firstNonEmpty([
      _planFromStripeObject(rawObject),
      _planFromStripeObject(hydratedSubscription),
      context.planId,
      metadata[CheckoutContext.planIdKey],
      metadata[CheckoutContext.legacyPlanKey],
    ]);
    if (_hasText(planId)) {
      metadata[CheckoutContext.planIdKey] ??= planId!;
      metadata[CheckoutContext.legacyPlanKey] ??= planId!;
    }

    final billingCycle = _firstNonEmpty([
      context.billingCycle,
      metadata[CheckoutContext.billingCycleKey],
      _billingCycleFromStripeObject(rawObject),
      _billingCycleFromStripeObject(hydratedSubscription),
    ]);
    if (_hasText(billingCycle)) {
      metadata[CheckoutContext.billingCycleKey] ??= billingCycle!;
    }

    return WebhookContext(
      eventId: context.eventId,
      eventType: context.eventType,
      objectType: context.objectType,
      objectId: context.objectId,
      customerId: customerId,
      subscriptionId: subscriptionId,
      checkoutSessionId: context.checkoutSessionId,
      invoiceId: context.invoiceId,
      paymentIntentId: context.paymentIntentId,
      tenantId: metadata[CheckoutContext.tenantIdKey],
      planId: planId,
      billingCycle: billingCycle,
      promoCode: _firstNonEmpty([
        context.promoCode,
        metadata[CheckoutContext.promoCodeKey],
      ]),
      referralId: _firstNonEmpty([
        context.referralId,
        metadata[CheckoutContext.referralIdKey],
        metadata[CheckoutContext.legacyReferralIdKey],
      ]),
      metadata: metadata,
      rawObject: rawObject,
      wasHydrated: context.wasHydrated || hydratedSubscription.isNotEmpty,
    );
  }

  WebhookContext _buildRawWebhookContext(Map<String, dynamic> event) {
    final rawObject = _mapValue(_mapValue(event['data'])['object']);
    final metadata = _extractMetadata(rawObject);
    final objectType = _stringValue(rawObject['object']) ?? 'unknown';

    return WebhookContext(
      eventId: _stringValue(event['id']),
      eventType: _stringValue(event['type']) ?? 'unknown',
      objectType: objectType,
      objectId: _stringValue(rawObject['id']),
      customerId: _stringValue(rawObject['customer']),
      subscriptionId: _resolveSubscriptionId(rawObject, null),
      checkoutSessionId: objectType == 'checkout.session'
          ? _stringValue(rawObject['id'])
          : null,
      invoiceId: objectType == 'invoice' ? _stringValue(rawObject['id']) : null,
      paymentIntentId: _stringValue(rawObject['payment_intent']),
      tenantId: metadata[CheckoutContext.tenantIdKey],
      planId:
          metadata[CheckoutContext.planIdKey] ??
          metadata[CheckoutContext.legacyPlanKey],
      billingCycle: metadata[CheckoutContext.billingCycleKey],
      promoCode: metadata[CheckoutContext.promoCodeKey],
      referralId:
          metadata[CheckoutContext.referralIdKey] ??
          metadata[CheckoutContext.legacyReferralIdKey],
      metadata: metadata,
      rawObject: rawObject,
    );
  }

  Future<Map<String, dynamic>> _fetchSubscription(
    String? subscriptionId,
  ) async {
    if (!_hasText(subscriptionId)) {
      return const <String, dynamic>{};
    }

    try {
      final response = await _billingService.stripeApiService.get(
        'subscriptions/$subscriptionId',
      );
      return _mapValue(response);
    } catch (e) {
      _logger.warning(
        'Unable to hydrate Stripe subscription $subscriptionId: $e',
      );
      return const <String, dynamic>{};
    }
  }

  Future<String?> _tenantIdFromCustomer(String? customerId) async {
    if (!_hasText(customerId)) {
      return null;
    }

    final tenant = await _tenantRepo.getTenantByStripeCustomerId(customerId!);
    return tenant?.id;
  }

  String? _resolveSubscriptionId(
    Map<String, dynamic> source,
    WebhookContext? context,
  ) {
    final value = _firstNonEmpty([
      context?.subscriptionId,
      _stringValue(source['subscription']),
      _stringValue(source['subscription_id']),
    ]);

    if (_hasText(value)) {
      return value;
    }

    if (_stringValue(source['object']) == 'subscription') {
      return _stringValue(source['id']);
    }

    return null;
  }

  Map<String, String> _extractMetadata(Map<String, dynamic> source) {
    final metadata = <String, String>{};

    void merge(dynamic candidate) {
      if (candidate is! Map) {
        return;
      }

      metadata.addAll(
        candidate.map<String, String>(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        ),
      );
    }

    merge(source['metadata']);

    final subscriptionDetails = _mapValue(source['subscription_details']);
    merge(subscriptionDetails['metadata']);

    final price = _mapValue(source['price']);
    merge(price['metadata']);

    final items = _mapValue(source['items']);
    final itemData = items['data'];
    if (itemData is List && itemData.isNotEmpty) {
      final firstItem = _mapValue(itemData.first);
      merge(firstItem['metadata']);
      merge(_mapValue(firstItem['price'])['metadata']);
    }

    return metadata;
  }

  String? _planFromStripeObject(Map<String, dynamic> source) {
    if (source.isEmpty) {
      return null;
    }

    final planFromPrice = _planForPriceId(_priceIdFromStripeObject(source));
    if (_hasText(planFromPrice)) {
      return planFromPrice;
    }

    final metadata = _extractMetadata(source);
    final explicitPlan = _firstNonEmpty([
      metadata[CheckoutContext.planIdKey],
      metadata[CheckoutContext.legacyPlanKey],
    ]);
    if (_hasText(explicitPlan)) {
      return explicitPlan;
    }

    return null;
  }

  String? _billingCycleFromStripeObject(Map<String, dynamic> source) {
    if (source.isEmpty) {
      return null;
    }

    final metadata = _extractMetadata(source);
    if (_hasText(metadata[CheckoutContext.billingCycleKey])) {
      return metadata[CheckoutContext.billingCycleKey];
    }

    switch ((_recurringIntervalFromStripeObject(source) ?? '').toLowerCase()) {
      case 'week':
        return BillingCycle.weekly.name;
      case 'month':
        return BillingCycle.monthly.name;
      case 'year':
        return BillingCycle.annual.name;
      default:
        return null;
    }
  }

  String? _priceIdFromStripeObject(Map<String, dynamic> source) {
    final directPriceId = _stringValue(_mapValue(source['price'])['id']);
    if (_hasText(directPriceId)) {
      return directPriceId;
    }

    final items = _mapValue(source['items']);
    final itemData = items['data'];
    if (itemData is List && itemData.isNotEmpty) {
      final firstItem = _mapValue(itemData.first);
      return _firstNonEmpty([
        _stringValue(_mapValue(firstItem['price'])['id']),
        _stringValue(_mapValue(firstItem['plan'])['id']),
      ]);
    }

    return _stringValue(_mapValue(source['plan'])['id']);
  }

  String? _recurringIntervalFromStripeObject(Map<String, dynamic> source) {
    final directRecurring = _mapValue(_mapValue(source['price'])['recurring']);
    final directInterval = _stringValue(directRecurring['interval']);
    if (_hasText(directInterval)) {
      return directInterval;
    }

    final items = _mapValue(source['items']);
    final itemData = items['data'];
    if (itemData is List && itemData.isNotEmpty) {
      final firstItem = _mapValue(itemData.first);
      final firstRecurring = _mapValue(
        _mapValue(firstItem['price'])['recurring'],
      );
      final firstInterval = _stringValue(firstRecurring['interval']);
      if (_hasText(firstInterval)) {
        return firstInterval;
      }
    }

    return _stringValue(_mapValue(source['plan'])['interval']);
  }

  String? _planForPriceId(String? priceId) {
    if (!_hasText(priceId)) {
      return null;
    }

    switch (priceId) {
      case var id when id == _cfg.stripePriceStandardAnnual:
        return SubscriptionTier.standard.name;
      case var id when id == _cfg.stripePriceEnhancedAnnual:
        return SubscriptionTier.enhanced.name;
      case var id when id == _cfg.stripePriceEnterpriseAnnual:
        return SubscriptionTier.enterprise.name;
      default:
        return null;
    }
  }

  Future<void> _runNonCriticalWebhookSideEffect(
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (e, st) {
      _logger.warning('Webhook side effect failed: $e');
      _logger.fine('$st');
    }
  }

  Future<_PlatformBillingRuntime> _createPlatformBillingRuntime() async {
    final appConnection = await _pool.getAppConnection();
    final gateway = _DcfStripeBillingGateway(this, _billingService);
    final catalog = BillingCatalog(
      productKey: 'dartcloudfunctions',
      priceCatalog: {
        _cfg.stripePriceStandardAnnual: const BillingPlanDefinition(
          priceId: 'standard-annual',
          planId: 'standard',
          billingCycle: 'annual',
        ),
        _cfg.stripePriceEnhancedAnnual: const BillingPlanDefinition(
          priceId: 'enhanced-annual',
          planId: 'enhanced',
          billingCycle: 'annual',
        ),
        _cfg.stripePriceEnterpriseAnnual: const BillingPlanDefinition(
          priceId: 'enterprise-annual',
          planId: 'enterprise',
          billingCycle: 'annual',
        ),
      },
    );

    final service = PlatformBillingService(
      catalog: catalog,
      stripeBilling: gateway,
      customerRepository: PostgresBillingCustomerRepository(appConnection),
      subscriptionRepository: PostgresBillingSubscriptionRepository(
        appConnection,
      ),
      invoiceRepository: PostgresBillingInvoiceRepository(appConnection),
      webhookEventRepository: PostgresBillingWebhookEventRepository(
        appConnection,
      ),
      snapshotProjector: _DcfBillingSnapshotProjector(_tenantRepo),
    );

    return _PlatformBillingRuntime(service: service, gateway: gateway);
  }

  Map<String, dynamic> _mapValue(dynamic value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map<String, dynamic>(
        (key, entryValue) => MapEntry(key.toString(), entryValue),
      );
    }
    return const <String, dynamic>{};
  }

  String? _stringValue(dynamic value) {
    final normalized = value?.toString().trim();
    if (normalized == null || normalized.isEmpty || normalized == 'null') {
      return null;
    }
    return normalized;
  }

  String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (_hasText(value)) {
        return value;
      }
    }
    return null;
  }

  bool _hasText(String? value) => value != null && value.trim().isNotEmpty;
}

class _PlatformBillingRuntime {
  final PlatformBillingService service;
  final _DcfStripeBillingGateway gateway;

  _PlatformBillingRuntime({required this.service, required this.gateway});
}

class _DcfStripeBillingGateway implements StripeBillingGateway {
  final BillingService _owner;
  final InternalSaasBillingService _billingService;

  _DcfStripeBillingGateway(this._owner, this._billingService);

  @override
  Map<String, dynamic> constructVerifiedWebhookEvent(
    String payload,
    String signatureHeader, {
    int tolerance = 300,
  }) {
    return _billingService.constructVerifiedWebhookEvent(
      payload,
      signatureHeader,
      tolerance: tolerance,
    );
  }

  @override
  Future<Map<String, dynamic>> getCustomer(String customerId) async {
    final response = await _billingService.stripeApiService.get(
      'customers/$customerId',
    );
    return _owner._mapValue(response);
  }

  @override
  Future<Map<String, dynamic>> getInvoice(String invoiceId) async {
    final response = await _billingService.stripeApiService.get(
      'invoices/$invoiceId',
    );
    return _owner._mapValue(response);
  }

  @override
  Future<Map<String, dynamic>> getSubscription(String subscriptionId) async {
    final response = await _billingService.stripeApiService.get(
      'subscriptions/$subscriptionId',
    );
    return _owner._mapValue(response);
  }

  @override
  Future<WebhookContext> resolveWebhookContext(Map<String, dynamic> event) {
    return _owner._resolveWebhookContext(event);
  }
}

class _DcfBillingSnapshotProjector implements BillingSnapshotProjector {
  final TenantRepository _tenantRepository;

  const _DcfBillingSnapshotProjector(this._tenantRepository);

  @override
  Future<void> projectCustomer(BillingCustomerRecord customer) async {
    await _tenantRepository.updateStripeCustomerId(
      tenantId: customer.tenantId,
      customerId: customer.externalCustomerId,
      customerName: customer.externalCustomerName,
    );
  }

  @override
  Future<void> projectInvoice(BillingInvoiceRecord invoice) async {}

  @override
  Future<void> projectSubscription(
    BillingSubscriptionRecord subscription,
  ) async {
    if (subscription.externalCustomerId.isNotEmpty) {
      await _tenantRepository.updateStripeCustomerId(
        tenantId: subscription.tenantId,
        customerId: subscription.externalCustomerId,
      );
    }

    await _tenantRepository.updateSubscription(
      tenantId: subscription.tenantId,
      plan: _parseTier(subscription.planId),
      status: _parseStatus(subscription.status),
      billingCycle: _parseBillingCycle(subscription.billingCycle),
      externalId: subscription.externalSubscriptionId,
      trialEndDate: subscription.trialEnd,
      canceledAt: subscription.canceledAt,
    );
  }

  SubscriptionTier _parseTier(String rawPlan) {
    switch (rawPlan.toLowerCase()) {
      case 'sandbox':
        return SubscriptionTier.sandbox;
      case 'standard':
        return SubscriptionTier.standard;
      case 'enhance':
      case 'enhanced':
        return SubscriptionTier.enhanced;
      case 'enterprise':
        return SubscriptionTier.enterprise;
      default:
        throw ArgumentError('Unsupported billing plan: $rawPlan');
    }
  }

  SubscriptionStatus _parseStatus(String rawStatus) {
    switch (rawStatus.toLowerCase()) {
      case 'canceled':
      case 'cancelled':
      case 'incomplete_expired':
        return SubscriptionStatus.canceled;
      case 'past_due':
      case 'pastdue':
      case 'unpaid':
        return SubscriptionStatus.pastDue;
      case 'paused':
      case 'pause':
        return SubscriptionStatus.paused;
      case 'trialing':
      case 'trial':
        return SubscriptionStatus.trialing;
      case 'incomplete':
        return SubscriptionStatus.incomplete;
      case 'active':
      default:
        return SubscriptionStatus.active;
    }
  }

  BillingCycle _parseBillingCycle(String rawCycle) {
    switch (rawCycle.toLowerCase()) {
      case 'week':
      case 'weekly':
        return BillingCycle.weekly;
      case 'month':
      case 'monthly':
        return BillingCycle.monthly;
      case 'year':
      case 'yearly':
      case 'annual':
      default:
        return BillingCycle.annual;
    }
  }
}
