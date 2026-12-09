import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/admin_auth/admin_invitation_controller.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_invitation_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('AdminInvitationController', () {
    test('requires super user role', () async {
      final controller = AdminInvitationController(_FakeInvitationService());

      final response = await controller.listInvitations(
        Request(
          'GET',
          Uri.parse('https://example.com/api/v1/admin/invitations'),
          context: {'role': 'viewer'},
        ),
      );
      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;

      expect(response.statusCode, 403);
      expect(payload['error'], 'Super user access required');
    });

    test('lists pending invitations', () async {
      final controller = AdminInvitationController(_FakeInvitationService());

      final response = await controller.listInvitations(
        Request(
          'GET',
          Uri.parse('https://example.com/api/v1/admin/invitations'),
          context: {'role': 'super_user'},
        ),
      );
      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;

      expect(response.statusCode, 200);
      expect(payload['success'], isTrue);
      expect(payload['total'], 1);
      expect(payload['data'], isA<List>());
    });

    test('creates invitation with inviter context', () async {
      final service = _FakeInvitationService();
      final controller = AdminInvitationController(service);

      final response = await controller.createInvitation(
        Request(
          'POST',
          Uri.parse('https://example.com/api/v1/admin/invitations'),
          context: {
            'role': 'super_user',
            'userId': 'admin_uid',
            'displayName': 'Admin User',
          },
          body: jsonEncode({'email': 'New.Admin@Example.com', 'role': 'admin'}),
        ),
      );
      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;

      expect(response.statusCode, 201);
      expect(payload['success'], isTrue);
      expect(payload['message'], 'Admin invitation sent successfully');
      expect(service.createdEmail, 'New.Admin@Example.com');
      expect(service.createdRole, 'admin');
      expect(service.inviterUserId, 'admin_uid');
      expect(service.inviterName, 'Admin User');
    });

    test('resends and revokes invitation by email', () async {
      final service = _FakeInvitationService();
      final controller = AdminInvitationController(service);
      final context = {'role': 'super_user', 'email': 'owner@aortem.io'};

      final resendResponse = await controller.resendInvitation(
        Request(
          'POST',
          Uri.parse('https://example.com/api/v1/admin/invitations/resend'),
          context: context,
          body: jsonEncode({'email': 'new.admin@example.com'}),
        ),
      );
      final resendPayload =
          jsonDecode(await resendResponse.readAsString())
              as Map<String, dynamic>;

      expect(resendResponse.statusCode, 200);
      expect(resendPayload['success'], isTrue);
      expect(service.resentEmail, 'new.admin@example.com');
      expect(service.inviterName, 'owner@aortem.io');

      final revokeResponse = await controller.revokeInvitation(
        Request(
          'DELETE',
          Uri.parse('https://example.com/api/v1/admin/invitations'),
          context: context,
          body: jsonEncode({'email': 'new.admin@example.com'}),
        ),
      );
      final revokePayload =
          jsonDecode(await revokeResponse.readAsString())
              as Map<String, dynamic>;

      expect(revokeResponse.statusCode, 200);
      expect(revokePayload['success'], isTrue);
      expect(revokePayload['data']['email'], 'new.admin@example.com');
      expect(service.revokedEmail, 'new.admin@example.com');
    });
  });
}

final class _FakeInvitationService implements AdminInvitationService {
  String? createdEmail;
  String? createdRole;
  String? inviterUserId;
  String? inviterName;
  String? resentEmail;
  String? revokedEmail;

  @override
  Future<List<Map<String, dynamic>>> listPendingInvitations() async {
    return [_invitation()];
  }

  @override
  Future<Map<String, dynamic>> createInvitation({
    required String email,
    required String role,
    required String inviterUserId,
    required String inviterName,
  }) async {
    createdEmail = email;
    createdRole = role;
    this.inviterUserId = inviterUserId;
    this.inviterName = inviterName;
    return _invitation(email: email, role: role);
  }

  @override
  Future<Map<String, dynamic>> resendInvitation({
    required String email,
    required String inviterName,
  }) async {
    resentEmail = email;
    this.inviterName = inviterName;
    return _invitation(email: email);
  }

  @override
  Future<void> revokeInvitation(String email) async {
    revokedEmail = email;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected AdminInvitationService call: ${invocation.memberName}',
    );
  }
}

Map<String, dynamic> _invitation({
  String email = 'new.admin@example.com',
  String role = 'viewer',
}) {
  return {
    'id': 'adm_inv_123',
    'email': email,
    'role': role,
    'invitedBy': 'admin_uid',
    'tenantId': 'admin',
    'expiresAt': '2026-05-06T00:00:00.000Z',
    'createdAt': '2026-04-29T00:00:00.000Z',
  };
}
