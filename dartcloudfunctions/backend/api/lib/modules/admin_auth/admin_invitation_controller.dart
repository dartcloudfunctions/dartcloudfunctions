import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/admin_auth/admin_invitation_service.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as logging;

class AdminInvitationController {
  final AdminInvitationService _service;
  final logging.Logger _logger = logging.Logger('AdminInvitationController');

  AdminInvitationController(this._service);

  Handler get listInvitations => _listInvitations;
  Handler get createInvitation => _createInvitation;
  Handler get resendInvitation => _resendInvitation;
  Handler get revokeInvitation => _revokeInvitation;

  Future<Response> _listInvitations(Request request) async {
    final denied = _requireSuperUser(request);
    if (denied != null) return denied;

    try {
      final invitations = await _service.listPendingInvitations();
      return _jsonResponse({
        'success': true,
        'data': invitations,
        'total': invitations.length,
      });
    } catch (e, st) {
      _logger.severe('Failed to list admin invitations: $e', e, st);
      return _errorResponse('Failed to list admin invitations: $e');
    }
  }

  Future<Response> _createInvitation(Request request) async {
    final denied = _requireSuperUser(request);
    if (denied != null) return denied;

    try {
      final body = await _readJsonBody(request);
      final invitation = await _service.createInvitation(
        email: body['email']?.toString() ?? '',
        role: body['role']?.toString() ?? 'viewer',
        inviterUserId: request.context['userId']?.toString() ?? '',
        inviterName:
            request.context['displayName']?.toString() ??
            request.context['email']?.toString() ??
            'DartCloudFunctions Admin',
      );

      return _jsonResponse({
        'success': true,
        'message': 'Admin invitation sent successfully',
        'data': invitation,
      }, statusCode: 201);
    } catch (e, st) {
      _logger.warning('Failed to create admin invitation: $e\n$st');
      return _mappedErrorResponse(e);
    }
  }

  Future<Response> _resendInvitation(Request request) async {
    final denied = _requireSuperUser(request);
    if (denied != null) return denied;

    try {
      final body = await _readJsonBody(request);
      final invitation = await _service.resendInvitation(
        email: body['email']?.toString() ?? '',
        inviterName:
            request.context['displayName']?.toString() ??
            request.context['email']?.toString() ??
            'DartCloudFunctions Admin',
      );

      return _jsonResponse({
        'success': true,
        'message': 'Admin invitation resent successfully',
        'data': invitation,
      });
    } catch (e, st) {
      _logger.warning('Failed to resend admin invitation: $e\n$st');
      return _mappedErrorResponse(e);
    }
  }

  Future<Response> _revokeInvitation(Request request) async {
    final denied = _requireSuperUser(request);
    if (denied != null) return denied;

    try {
      final body = await _readJsonBody(request);
      final email = body['email']?.toString() ?? '';
      await _service.revokeInvitation(email);

      return _jsonResponse({
        'success': true,
        'message': 'Admin invitation revoked successfully',
        'data': {'email': email.trim().toLowerCase()},
      });
    } catch (e, st) {
      _logger.warning('Failed to revoke admin invitation: $e\n$st');
      return _mappedErrorResponse(e);
    }
  }

  Response? _requireSuperUser(Request request) {
    if (request.context['role'] == 'super_user') {
      return null;
    }

    return _errorResponse('Super user access required', 403);
  }

  Future<Map<String, dynamic>> _readJsonBody(Request request) async {
    final body = await request.readAsString();
    if (body.trim().isEmpty) {
      return <String, dynamic>{};
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('JSON object request body is required');
    }

    return decoded;
  }

  Response _mappedErrorResponse(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    final lower = message.toLowerCase();

    if (lower.contains('required') ||
        lower.contains('valid email') ||
        lower.contains('invalid role')) {
      return _errorResponse(message, 400);
    }

    if (lower.contains('already has') || lower.contains('already exists')) {
      return _errorResponse(message, 409);
    }

    if (lower.contains('no pending')) {
      return _errorResponse(message, 404);
    }

    return _errorResponse(message);
  }

  Response _jsonResponse(dynamic body, {int statusCode = 200}) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Response _errorResponse(String message, [int statusCode = 500]) {
    return Response(
      statusCode,
      body: jsonEncode({'error': message}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
