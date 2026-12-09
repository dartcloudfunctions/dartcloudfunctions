import 'package:dartcloudfunctions_core/entities/user.dart';
import 'package:test/test.dart';

void main() {
  test(
    'UserModel keeps tenant_id canonical instead of falling back to organization_id',
    () {
      final user = UserModel.fromJson({
        'id': 1,
        'uid': 'uid_123',
        'email': 'owner@example.com',
        'display_name': 'Owner',
        'role': 'owner',
        'user_type': 'user',
        'is_active': true,
        'tenant_id': null,
        'organization_id': 'legacy_org_only',
        'created_at': '2026-03-01T00:00:00.000Z',
        'updated_at': '2026-03-01T00:00:00.000Z',
      });

      expect(user.tenantId, isNull);
      expect(user.organizationId, 'legacy_org_only');
      expect(user.toJson()['tenant_id'], isNull);
    },
  );
}
