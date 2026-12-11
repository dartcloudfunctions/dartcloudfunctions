import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

import 'billing_product_markers.dart';

typedef StripeApiGet =
    Future<Map<String, dynamic>> Function(
      String path, {
      Map<String, dynamic>? queryParams,
    });

class SubscriptionSnapshotReconciler {
  final TenantRepository _tenantRepository;
  final StripeApiGet _stripeGet;
  final String? _standardPriceId;
  final String? _enhancedPriceId;
  final String? _enterprisePriceId;
  final Set<String> _paidPlanPriceIds;
  final LOGGING.Logger _logger;

  SubscriptionSnapshotReconciler({
    required TenantRepository tenantRepository,
    required StripeApiGet stripeGet,
    required String? standardPriceId,
    required String? enhancedPriceId,
    required String? enterprisePriceId,
    LOGGING.Logger? logger,
  }) : _tenantRepository = tenantRepository,
       _stripeGet = stripeGet,
       _standardPriceId = _normalizePriceId(standardPriceId),
       _enhancedPriceId = _normalizePriceId(enhancedPriceId),
       _enterprisePriceId = _normalizePriceId(enterprisePriceId),
       _paidPlanPriceIds = [standardPriceId, enhancedPriceId, enterprisePriceId]
           .where(_hasText)
           .map((id) {
             return id!.trim();
           })
           .toSet(),
       _logger = logger ?? LOGGING.Logger('SubscriptionSnapshotReconciler');

  factory SubscriptionSnapshotReconciler.fromConfig(
    AppConfiguration config,
    TenantRepository tenantRepository,
  ) {
    return SubscriptionSnapshotReconciler(
      tenantRepository: tenantRepository,
      stripeGet: (path, {queryParams}) async {
        if (config.stripeSecretKey.isEmpty) {
          throw StateError('Stripe subscription reconciliation is unavailable');
        }
        final uri = Uri.https('api.stripe.com', '/v1/$path', {
          for (final entry in (queryParams ?? {}).entries)
            entry.key: entry.value.toString(),
        });
        final response = await http
            .get(
              uri,
              headers: {
                'Authorization': 'Bearer ${config.stripeSecretKey}',
                'Stripe-Version': '2025-05-28.basil',
              },
            )
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          throw StateError(
            'Stripe subscription lookup returned HTTP ${response.statusCode}',
          );
        }
        return jsonDecode(utf8.decode(response.bodyBytes))
            as Map<String, dynamic>;
      },
      standardPriceId: config.stripePriceStandardAnnual,
      enhancedPriceId: config.stripePriceEnhancedAnnual,
      enterprisePriceId: config.stripePriceEnterpriseAnnual,
    );
  }

  Future<Tenant> reconcile(Tenant tenant) async {
    final customerId = _stringValue(tenant.stripeCustomerId);
    final storedSubscriptionId = _stringValue(tenant.subscription?.externalId);
    if (!_hasText(customerId) && !_hasText(storedSubscriptionId)) {
      return tenant;
    }

    try {
      Map<String, dynamic>? stripeSubscription;
      if (_hasText(customerId)) {
        final currentSubscription = await _findManageableStripeSubscription(
          customerId: customerId!,
        );
        final subscriptionId = _stringValue(currentSubscription?['id']);
        if (_hasText(subscriptionId)) {
          stripeSubscription = _mapValue(
            await _stripeGet('subscriptions/$subscriptionId'),
          );
        }
      }

      if (stripeSubscription == null && _hasText(storedSubscriptionId)) {
        final storedSubscription = _mapValue(
          await _stripeGet('subscriptions/$storedSubscriptionId'),
        );
        if (_isDartCloudFunctionsSubscription(
          storedSubscription,
          tenantSubscriptionId: storedSubscriptionId,
        )) {
          stripeSubscription = storedSubscription;
        } else {
          _logger.warning(
            'Ignoring stored subscription externalId $storedSubscriptionId for '
            'tenant ${tenant.id} because Stripe does not identify it as a '
            '$dartCloudFunctionsProductKey paid subscription.',
          );
        }
      }

      if (stripeSubscription == null) {
        return tenant;
      }

      return await _projectStripeSubscriptionToTenant(
            tenant: tenant,
            subscription: stripeSubscription,
          ) ??
          tenant;
    } catch (e, st) {
      _logger.warning(
        'Unable to reconcile Stripe subscription snapshot for tenant '
        '${tenant.id}: $e',
      );
      _logger.fine('$st');
      return tenant;
    }
  }

  Future<Map<String, dynamic>?> _findManageableStripeSubscription({
    required String customerId,
  }) async {
    final response = await _stripeGet(
      'subscriptions',
      queryParams: {'customer': customerId, 'status': 'all', 'limit': 100},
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

      if (!_isDartCloudFunctionsSubscription(subscriptionMap)) {
        _logger.info(
          'Ignoring Stripe subscription ${subscriptionMap['id']} because it '
          'is not marked for $dartCloudFunctionsProductKey.',
        );
        continue;
      }

      return subscriptionMap;
    }

    return null;
  }

  bool _isDartCloudFunctionsSubscription(
    Map<String, dynamic> subscription, {
    String? tenantSubscriptionId,
  }) {
    if (!isDartCloudFunctionsStripeSubscription(
      subscription,
      tenantSubscriptionId: tenantSubscriptionId,
    )) {
      return false;
    }

    if (!_usesAllowedSubscriptionPrice(subscription)) {
      _logger.info(
        'Ignoring Stripe subscription ${subscription['id']} because its price '
        'is not a configured $dartCloudFunctionsProductKey paid plan price.',
      );
      return false;
    }

    return true;
  }

  Future<Tenant?> _projectStripeSubscriptionToTenant({
    required Tenant tenant,
    required Map<String, dynamic> subscription,
  }) async {
    final subscriptionId = _stringValue(subscription['id']);
    final planId = _planFromStripeObject(subscription);
    if (!_hasText(subscriptionId) || !_hasText(planId)) {
      return null;
    }

    final customerId = _stringValue(subscription['customer']);
    if (_hasText(customerId) && customerId != tenant.stripeCustomerId) {
      await _tenantRepository.updateStripeCustomerId(
        tenantId: tenant.id,
        customerId: customerId!,
      );
    }

    return _tenantRepository.updateSubscription(
      tenantId: tenant.id,
      plan: _tierFromPlanId(planId!),
      status: _statusFromStripeStatus(_stringValue(subscription['status'])),
      billingCycle: _billingCycleFromPlanInterval(
        _billingCycleFromStripeObject(subscription),
      ),
      externalId: subscriptionId,
      trialEndDate: _dateTimeFromStripeSeconds(subscription['trial_end']),
      canceledAt: _dateTimeFromStripeSeconds(subscription['canceled_at']),
    );
  }

  bool _usesAllowedSubscriptionPrice(Map<String, dynamic> subscription) {
    if (_paidPlanPriceIds.isEmpty) {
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
      if (_hasText(priceId) && _paidPlanPriceIds.contains(priceId)) {
        return true;
      }
    }

    return false;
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
    return _firstNonEmpty([
      metadata['plan_id'],
      metadata['plan'],
    ]);
  }

  String? _billingCycleFromStripeObject(Map<String, dynamic> source) {
    if (source.isEmpty) {
      return null;
    }

    final metadata = _extractMetadata(source);
    if (_hasText(metadata['billing_cycle'])) {
      return metadata['billing_cycle'];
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

    final normalized = priceId!.trim();
    switch (normalized) {
      case var id when id == _standardPriceId:
        return SubscriptionTier.standard.name;
      case var id when id == _enhancedPriceId:
        return SubscriptionTier.enhanced.name;
      case var id when id == _enterprisePriceId:
        return SubscriptionTier.enterprise.name;
      default:
        return null;
    }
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

  SubscriptionTier _tierFromPlanId(String rawPlan) {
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

  SubscriptionStatus _statusFromStripeStatus(String? rawStatus) {
    switch (rawStatus?.toLowerCase()) {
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

  BillingCycle _billingCycleFromPlanInterval(String? rawCycle) {
    switch (rawCycle?.toLowerCase()) {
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

  DateTime? _dateTimeFromStripeSeconds(dynamic value) {
    if (value == null) {
      return null;
    }

    final seconds = value is int ? value : int.tryParse(value.toString());
    if (seconds == null || seconds <= 0) {
      return null;
    }

    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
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

  static bool _hasText(String? value) {
    return value != null && value.trim().isNotEmpty;
  }
}

String? _normalizePriceId(String? value) {
  final normalized = value?.trim();
  if (normalized == null || normalized.isEmpty) {
    return null;
  }
  return normalized;
}
