import 'package:dartcloudfunctions_api/modules/users/team_role_policy.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeManagedTeamRole', () {
    test('normalizes supported team roles', () {
      expect(normalizeManagedTeamRole(' Owner '), 'owner');
      expect(normalizeManagedTeamRole('ADMIN'), 'admin');
      expect(normalizeManagedTeamRole('editor'), 'editor');
      expect(normalizeManagedTeamRole('viewer'), 'viewer');
    });

    test('rejects unsupported roles', () {
      expect(normalizeManagedTeamRole('super_admin'), isNull);
      expect(normalizeManagedTeamRole(''), isNull);
    });
  });

  group('assertTeamRoleChangeAllowed', () {
    test('allows owner to promote a teammate within the same tenant', () {
      expect(
        () => assertTeamRoleChangeAllowed(
          requesterRole: 'owner',
          requesterTenantId: 'tenant_123',
          targetRole: 'viewer',
          targetTenantId: 'tenant_123',
          newRole: 'admin',
          targetIsActive: true,
          activeOwnerCount: 1,
        ),
        returnsNormally,
      );
    });

    test('rejects cross-tenant role changes', () {
      expect(
        () => assertTeamRoleChangeAllowed(
          requesterRole: 'owner',
          requesterTenantId: 'tenant_a',
          targetRole: 'viewer',
          targetTenantId: 'tenant_b',
          newRole: 'editor',
          targetIsActive: true,
          activeOwnerCount: 1,
        ),
        throwsA(
          isA<TeamRoleChangeException>().having(
            (e) => e.message,
            'message',
            'Target user not found in requester tenant',
          ),
        ),
      );
    });

    test('rejects admin attempts to demote an owner', () {
      expect(
        () => assertTeamRoleChangeAllowed(
          requesterRole: 'admin',
          requesterTenantId: 'tenant_123',
          targetRole: 'owner',
          targetTenantId: 'tenant_123',
          newRole: 'viewer',
          targetIsActive: true,
          activeOwnerCount: 1,
        ),
        throwsA(
          isA<TeamRoleChangeException>().having(
            (e) => e.message,
            'message',
            'Unauthorized: Only owners can change an owner role',
          ),
        ),
      );
    });

    test('rejects demoting the last owner', () {
      expect(
        () => assertTeamRoleChangeAllowed(
          requesterRole: 'owner',
          requesterTenantId: 'tenant_123',
          targetRole: 'owner',
          targetTenantId: 'tenant_123',
          newRole: 'viewer',
          targetIsActive: true,
          activeOwnerCount: 1,
        ),
        throwsA(
          isA<TeamRoleChangeException>().having(
            (e) => e.message,
            'message',
            'Cannot demote the only owner in the organization',
          ),
        ),
      );
    });
  });
}
