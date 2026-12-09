import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:dartcloudfunctions_core/value_objects/tenant_subscription.dart';
import 'package:test/test.dart';

void main() {
  test(
    'TenantSubscription.fromJson preserves a standard weekly subscription',
    () {
      final subscription = TenantSubscription.fromJson({
        'plan': 'standard',
        'status': 'active',
        'billingCycle': 'weekly',
        'startDate': '2026-03-01T00:00:00.000Z',
        'endDate': null,
        'externalId': 'sub_123',
        'trialEndDate': null,
      });

      expect(subscription.plan, SubscriptionTier.standard);
      expect(subscription.status, SubscriptionStatus.active);
      expect(subscription.billingCycle, BillingCycle.weekly);
      expect(subscription.externalId, 'sub_123');
    },
  );

  test(
    'TenantSubscription.fromJson preserves paused cancellation metadata',
    () {
      final subscription = TenantSubscription.fromJson({
        'plan': 'standard',
        'status': 'paused',
        'billingCycle': 'annual',
        'startDate': '2026-03-01T00:00:00.000Z',
        'canceledAt': '2026-04-01T00:00:00.000Z',
      });

      expect(subscription.status, SubscriptionStatus.paused);
      expect(
        subscription.canceledAt,
        DateTime.parse('2026-04-01T00:00:00.000Z'),
      );
    },
  );
}
