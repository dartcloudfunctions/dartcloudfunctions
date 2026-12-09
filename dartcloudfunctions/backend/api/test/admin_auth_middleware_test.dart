import 'package:dartcloudfunctions_api/modules/admin_auth/admin_role_policy.dart';
import 'package:test/test.dart';

void main() {
  group('admin invitation roles', () {
    test('accepts admin-capable invitation roles', () {
      expect(isAdminInvitationRole('viewer'), isTrue);
      expect(isAdminInvitationRole('admin'), isTrue);
    });

    test('normalizes role values before matching', () {
      expect(isAdminInvitationRole(' Admin '), isTrue);
      expect(isAdminInvitationRole(' VIEWER '), isTrue);
    });

    test('rejects non-invitable roles', () {
      expect(isAdminInvitationRole('editor'), isFalse);
      expect(isAdminInvitationRole('owner'), isFalse);
      expect(isAdminInvitationRole('aortem_support'), isFalse);
      expect(isAdminInvitationRole('super_admin'), isFalse);
      expect(isAdminInvitationRole('super_user'), isFalse);
      expect(isAdminInvitationRole(null), isFalse);
    });

    test('orders role levels for invitation upgrades', () {
      expect(adminRoleLevel('viewer'), lessThan(adminRoleLevel('admin')));
      expect(adminRoleLevel('admin'), lessThan(adminRoleLevel('super_user')));
      expect(adminRoleLevel('super_admin'), 0);
    });

    test('restricts super user emails to configured allowlist', () {
      final env = {
        'ADMIN_SUPER_USER_EMAILS': 'jandrews@aortem.io, ssiddiqui@aortem.io',
      };

      expect(
        isAllowedSuperUserEmail('JAndrews@aortem.io', environment: env),
        isTrue,
      );
      expect(
        isAllowedSuperUserEmail('other@aortem.io', environment: env),
        isFalse,
      );
    });
  });
}
