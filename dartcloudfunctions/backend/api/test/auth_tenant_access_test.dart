import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:test/test.dart';

void main() {
  group('selectActiveTenantMembership', () {
    final memberships = [
      {
        'tenant_id': 'invited_tenant',
        'tenant_name': 'Invited Tenant',
        'role': 'viewer',
      },
      {
        'tenant_id': 'owned_tenant',
        'tenant_name': 'Owned Tenant',
        'role': 'owner',
      },
    ];

    test('uses an accessible preferred tenant when present', () {
      final selected = selectActiveTenantMembership(
        uid: 'user_123',
        memberships: memberships,
        canonicalTenantId: 'owned_tenant',
        preferredTenantId: 'invited_tenant',
      );

      expect(selected['tenant_id'], 'invited_tenant');
    });

    test('throws on an inaccessible preferred tenant in strict mode', () {
      expect(
        () => selectActiveTenantMembership(
          uid: 'user_123',
          memberships: memberships,
          canonicalTenantId: 'owned_tenant',
          preferredTenantId: 'removed_tenant',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('is not a member of tenant removed_tenant'),
          ),
        ),
      );
    });

    test('falls back to canonical tenant for stale login tenant state', () {
      final selected = selectActiveTenantMembership(
        uid: 'user_123',
        memberships: memberships,
        canonicalTenantId: 'owned_tenant',
        preferredTenantId: 'removed_tenant',
        strictPreferredTenant: false,
      );

      expect(selected['tenant_id'], 'owned_tenant');
      expect(selected['role'], 'owner');
    });

    test('falls back to first membership when canonical tenant is absent', () {
      final selected = selectActiveTenantMembership(
        uid: 'user_123',
        memberships: memberships,
        canonicalTenantId: 'missing_canonical',
        preferredTenantId: 'removed_tenant',
        strictPreferredTenant: false,
      );

      expect(selected['tenant_id'], 'invited_tenant');
    });
  });
}
