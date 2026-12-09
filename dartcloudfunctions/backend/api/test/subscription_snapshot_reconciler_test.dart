import 'package:dartcloudfunctions_api/modules/billing/subscription_snapshot_reconciler.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:dartcloudfunctions_core/value_objects/tenant_subscription.dart';
import 'package:test/test.dart';

void main() {
  group('SubscriptionSnapshotReconciler', () {
    test('projects a newer Stripe plan into a stale tenant snapshot', () async {
      final tenant = _tenant(
        stripeCustomerId: 'cus_123',
        subscription: _subscription(
          plan: SubscriptionTier.standard,
          externalId: 'sub_123',
        ),
      );
      final repository = _FakeTenantRepository(tenant);
      final calls = <String>[];
      final reconciler = _reconciler(repository, (path, {queryParams}) async {
        calls.add(path);
        if (path == 'subscriptions') {
          expect(queryParams?['customer'], 'cus_123');
          return {
            'data': [
              _stripeSubscription(
                priceId: 'price_enhanced',
                subscriptionId: 'sub_123',
              ),
            ],
          };
        }

        if (path == 'subscriptions/sub_123') {
          return _stripeSubscription(
            priceId: 'price_enhanced',
            subscriptionId: 'sub_123',
          );
        }

        throw StateError('Unexpected Stripe path $path');
      });

      final result = await reconciler.reconcile(tenant);

      expect(calls, ['subscriptions', 'subscriptions/sub_123']);
      expect(result.subscription?.plan, SubscriptionTier.enhanced);
      expect(result.subscription?.status, SubscriptionStatus.active);
      expect(result.subscription?.billingCycle, BillingCycle.annual);
      expect(result.subscription?.externalId, 'sub_123');
      expect(repository.updateSubscriptionCalls, 1);
    });

    test(
      'uses stored subscription id when no Stripe customer is linked',
      () async {
        final tenant = _tenant(
          stripeCustomerId: null,
          subscription: _subscription(
            plan: SubscriptionTier.standard,
            externalId: 'sub_456',
          ),
        );
        final repository = _FakeTenantRepository(tenant);
        final calls = <String>[];
        final reconciler = _reconciler(repository, (path, {queryParams}) async {
          calls.add(path);
          expect(queryParams, isNull);
          return _stripeSubscription(
            priceId: 'price_enhanced',
            subscriptionId: 'sub_456',
          );
        });

        final result = await reconciler.reconcile(tenant);

        expect(calls, ['subscriptions/sub_456']);
        expect(result.subscription?.plan, SubscriptionTier.enhanced);
        expect(repository.updateSubscriptionCalls, 1);
      },
    );

    test(
      'does not project a stored external id for another product price',
      () async {
        final tenant = _tenant(
          stripeCustomerId: null,
          subscription: _subscription(
            plan: SubscriptionTier.standard,
            externalId: 'sub_intellitoggle_123',
          ),
        );
        final repository = _FakeTenantRepository(tenant);
        final calls = <String>[];
        final reconciler = _reconciler(repository, (path, {queryParams}) async {
          calls.add(path);
          expect(queryParams, isNull);
          return _stripeSubscription(
            priceId: 'price_intellitoggle',
            subscriptionId: 'sub_intellitoggle_123',
          );
        });

        final result = await reconciler.reconcile(tenant);

        expect(calls, ['subscriptions/sub_intellitoggle_123']);
        expect(result, same(tenant));
        expect(repository.updateSubscriptionCalls, 0);
      },
    );

    test(
      'does not call Stripe when the tenant has no billing linkage',
      () async {
        final tenant = _tenant(subscription: null, stripeCustomerId: null);
        final repository = _FakeTenantRepository(tenant);
        final reconciler = _reconciler(repository, (path, {queryParams}) {
          throw StateError('Stripe should not be called');
        });

        final result = await reconciler.reconcile(tenant);

        expect(result, same(tenant));
        expect(repository.updateSubscriptionCalls, 0);
      },
    );

    test(
      'does not import another Aortem product subscription for the same customer',
      () async {
        final tenant = _tenant(stripeCustomerId: 'cus_123', subscription: null);
        final repository = _FakeTenantRepository(tenant);
        final calls = <String>[];
        final reconciler = _reconciler(repository, (path, {queryParams}) async {
          calls.add(path);
          if (path == 'subscriptions') {
            expect(queryParams?['customer'], 'cus_123');
            return {
              'data': [
                _stripeSubscription(
                  priceId: 'price_standard',
                  subscriptionId: 'sub_intellitoggle_123',
                  productKey: 'intellitoggle',
                ),
              ],
            };
          }

          throw StateError('Unexpected Stripe path $path');
        });

        final result = await reconciler.reconcile(tenant);

        expect(calls, ['subscriptions']);
        expect(result, same(tenant));
        expect(repository.updateSubscriptionCalls, 0);
      },
    );

    test(
      'does not let a stale stored id reimport another product subscription',
      () async {
        final tenant = _tenant(
          stripeCustomerId: 'cus_123',
          subscription: _subscription(
            plan: SubscriptionTier.standard,
            externalId: 'sub_intellitoggle_123',
          ),
        );
        final repository = _FakeTenantRepository(tenant);
        final calls = <String>[];
        final reconciler = _reconciler(repository, (path, {queryParams}) async {
          calls.add(path);
          if (path == 'subscriptions') {
            expect(queryParams?['customer'], 'cus_123');
            return {
              'data': [
                _stripeSubscription(
                  priceId: 'price_intellitoggle',
                  subscriptionId: 'sub_intellitoggle_123',
                  productKey: 'intellitoggle',
                ),
              ],
            };
          }

          if (path == 'subscriptions/sub_intellitoggle_123') {
            return _stripeSubscription(
              priceId: 'price_intellitoggle',
              subscriptionId: 'sub_intellitoggle_123',
              productKey: 'intellitoggle',
            );
          }

          throw StateError('Unexpected Stripe path $path');
        });

        final result = await reconciler.reconcile(tenant);

        expect(calls, ['subscriptions', 'subscriptions/sub_intellitoggle_123']);
        expect(result, same(tenant));
        expect(repository.updateSubscriptionCalls, 0);
      },
    );

    test(
      'projects the DartCloudFunctions subscription when a shared customer has multiple products',
      () async {
        final tenant = _tenant(stripeCustomerId: 'cus_123', subscription: null);
        final repository = _FakeTenantRepository(tenant);
        final calls = <String>[];
        final reconciler = _reconciler(repository, (path, {queryParams}) async {
          calls.add(path);
          if (path == 'subscriptions') {
            expect(queryParams?['customer'], 'cus_123');
            return {
              'data': [
                _stripeSubscription(
                  priceId: 'price_standard',
                  subscriptionId: 'sub_intellitoggle_123',
                  productKey: 'intellitoggle',
                ),
                _stripeSubscription(
                  priceId: 'price_enhanced',
                  subscriptionId: 'sub_dcf_123',
                  productKey: 'dartcloudfunctions',
                ),
              ],
            };
          }

          if (path == 'subscriptions/sub_dcf_123') {
            return _stripeSubscription(
              priceId: 'price_enhanced',
              subscriptionId: 'sub_dcf_123',
              productKey: 'dartcloudfunctions',
            );
          }

          throw StateError('Unexpected Stripe path $path');
        });

        final result = await reconciler.reconcile(tenant);

        expect(calls, ['subscriptions', 'subscriptions/sub_dcf_123']);
        expect(result.subscription?.plan, SubscriptionTier.enhanced);
        expect(result.subscription?.externalId, 'sub_dcf_123');
        expect(repository.updateSubscriptionCalls, 1);
      },
    );
  });
}

SubscriptionSnapshotReconciler _reconciler(
  TenantRepository repository,
  StripeApiGet stripeGet,
) {
  return SubscriptionSnapshotReconciler(
    tenantRepository: repository,
    stripeGet: stripeGet,
    standardPriceId: 'price_standard',
    enhancedPriceId: 'price_enhanced',
    enterprisePriceId: 'price_enterprise',
  );
}

Map<String, dynamic> _stripeSubscription({
  required String priceId,
  required String subscriptionId,
  String? productKey,
}) {
  return {
    'id': subscriptionId,
    'object': 'subscription',
    'status': 'active',
    'customer': 'cus_123',
    if (productKey != null) 'metadata': {'product_key': productKey},
    'items': {
      'data': [
        {
          'id': 'si_123',
          'quantity': 1,
          'price': {
            'id': priceId,
            'recurring': {'interval': 'year'},
          },
        },
      ],
    },
  };
}

Tenant _tenant({String? stripeCustomerId, TenantSubscription? subscription}) {
  final now = DateTime.utc(2026, 5, 11);
  return Tenant(
    id: 'tenant_123',
    name: 'Test Tenant',
    primaryEmail: 'owner@example.com',
    ownerId: 'uid_123',
    stripeCustomerId: stripeCustomerId,
    subscription: subscription,
    isActive: true,
    isSandbox: false,
    createdAt: now,
    updatedAt: now,
  );
}

TenantSubscription _subscription({
  required SubscriptionTier plan,
  required String externalId,
}) {
  return TenantSubscription(
    plan: plan,
    status: SubscriptionStatus.active,
    billingCycle: BillingCycle.annual,
    startDate: DateTime.utc(2026, 5, 1),
    externalId: externalId,
  );
}

class _FakeTenantRepository implements TenantRepository {
  _FakeTenantRepository(this.tenant);

  Tenant tenant;
  int updateSubscriptionCalls = 0;

  @override
  Future<Tenant> updateSubscription({
    required String tenantId,
    required SubscriptionTier plan,
    required SubscriptionStatus status,
    required BillingCycle billingCycle,
    String? externalId,
    DateTime? trialEndDate,
    DateTime? canceledAt,
  }) async {
    updateSubscriptionCalls += 1;
    tenant = tenant.copyWith(
      subscription: TenantSubscription(
        plan: plan,
        status: status,
        billingCycle: billingCycle,
        startDate: tenant.subscription?.startDate ?? DateTime.now().toUtc(),
        externalId: externalId,
        trialEndDate: trialEndDate,
        canceledAt: canceledAt,
      ),
      isSandbox: plan == SubscriptionTier.sandbox,
      updatedAt: DateTime.now().toUtc(),
    );
    return tenant;
  }

  @override
  Future<void> updateStripeCustomerId({
    required String tenantId,
    required String customerId,
    String? customerName,
  }) async {
    tenant = tenant.copyWith(stripeCustomerId: customerId);
  }

  @override
  Future<Tenant?> getTenantById(String id) async {
    return tenant.id == id ? tenant : null;
  }

  @override
  Future<Tenant> createTenant(Tenant tenant) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteTenant(String id) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteTenantAndUsers(String tenantId) {
    throw UnimplementedError();
  }

  @override
  Future<List<String>> findExpiredSandboxTenantIds() {
    throw UnimplementedError();
  }

  @override
  Future<String?> getLinkedBucketName(String tenantId) {
    throw UnimplementedError();
  }

  @override
  Future<Tenant?> getTenantByOwnerId(String ownerId) {
    throw UnimplementedError();
  }

  @override
  Future<Tenant?> getTenantByStripeCustomerId(String customerId) async {
    return tenant.stripeCustomerId == customerId ? tenant : null;
  }

  @override
  Future<Map<String, dynamic>> getUserSubscriptionStatus(String userId) {
    throw UnimplementedError();
  }

  @override
  Future<List<String>> getUserUidsByTenant(String tenantId) {
    throw UnimplementedError();
  }

  @override
  Future<bool> isWebhookProcessed(String eventId) {
    throw UnimplementedError();
  }

  @override
  Future<List<Tenant>> listTenants() {
    throw UnimplementedError();
  }

  @override
  Future<void> markWebhookProcessed(String eventId) {
    throw UnimplementedError();
  }

  @override
  Future<void> updateGcsBucketName({
    required String tenantId,
    required String bucketName,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> updateSubscriptionStatus({
    required String tenantId,
    required SubscriptionStatus status,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<Tenant> updateTenant(String id, Map<String, dynamic> updates) {
    throw UnimplementedError();
  }
}
