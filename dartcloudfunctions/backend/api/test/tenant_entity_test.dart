import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:test/test.dart';

void main() {
  test('Tenant.fromMap decodes subscription JSON stored as a string', () {
    final tenant = Tenant.fromMap({
      'id': 'tenant_123',
      'name': 'Acme',
      'primary_email': 'owner@example.com',
      'contact_name': 'Owner',
      'owner_id': 'uid_123',
      'is_active': true,
      'is_sandbox': false,
      'subscription':
          '{"plan":"standard","status":"active","billingCycle":"annual","startDate":"2026-03-01T00:00:00.000Z","endDate":null,"externalId":"sub_123","trialEndDate":null}',
      'sandbox_account': null,
      'created_at': '2026-03-01T00:00:00.000Z',
      'updated_at': '2026-03-01T00:00:00.000Z',
      'stripe_customer_id': null,
      'stripe_customer_name': null,
    });

    expect(tenant.subscription, isNotNull);
    expect(tenant.subscription!.plan, SubscriptionTier.standard);
    expect(tenant.subscription!.externalId, 'sub_123');
  });

  test('Tenant.fromMap treats an empty subscription object as null', () {
    final tenant = Tenant.fromMap({
      'id': 'tenant_legacy_empty',
      'name': 'Legacy Empty',
      'primary_email': 'owner@example.com',
      'contact_name': 'Owner',
      'owner_id': 'uid_legacy_empty',
      'is_active': true,
      'is_sandbox': false,
      'subscription': {},
      'sandbox_account': null,
      'created_at': '2026-03-01T00:00:00.000Z',
      'updated_at': '2026-03-01T00:00:00.000Z',
      'stripe_customer_id': 'cus_legacy_empty',
      'stripe_customer_name': null,
    });

    expect(tenant.subscription, isNull);
  });

  test('Tenant.fromMap treats invalid legacy subscription values as null', () {
    final tenant = Tenant.fromMap({
      'id': 'tenant_legacy_invalid',
      'name': 'Legacy Invalid',
      'primary_email': 'owner@example.com',
      'contact_name': 'Owner',
      'owner_id': 'uid_legacy_invalid',
      'is_active': true,
      'is_sandbox': false,
      'subscription': '{"plan":"","status":"active","billingCycle":"annual"}',
      'sandbox_account': null,
      'created_at': '2026-03-01T00:00:00.000Z',
      'updated_at': '2026-03-01T00:00:00.000Z',
      'stripe_customer_id': 'cus_legacy_invalid',
      'stripe_customer_name': null,
    });

    expect(tenant.subscription, isNull);
  });
}
