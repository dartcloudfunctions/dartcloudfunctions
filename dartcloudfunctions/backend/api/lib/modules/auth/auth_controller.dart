import 'dart:convert';
import 'dart:io' show HttpStatus;

import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:dartcloudfunctions_api/modules/auth/password_reset_email_sender.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';

class AuthController {
  final AuthService _svc;

  AuthController(this._svc);

  Future<Map<String, dynamic>> _verifyIdTokenFromBody(Request req) async {
    final body = jsonDecode(await req.readAsString());
    final idToken = (body['idToken'] ?? '').toString().trim();
    if (idToken.isEmpty) {
      throw Exception('ID token is required');
    }

    final decoded = await _svc.verifyIdToken(idToken);
    final uid =
        decoded['uid']?.toString() ??
        decoded['user_id']?.toString() ??
        decoded['sub']?.toString();
    if (uid == null || uid.isEmpty) {
      throw Exception('Firebase ID token is missing uid/user_id/sub.');
    }

    final providerId = extractSignInProvider(decoded);
    final email = await _svc.resolveVerifiedEmail(uid, decoded);
    if (email == null) {
      throw Exception(
        'A verified email address is required for sign-in and billing.',
      );
    }

    String? name = decoded['name'] as String?;
    name ??= decoded['displayName'] as String?;
    name ??= email.split('@').first;

    final preferredTenantId =
        (body['tenant_id'] ??
                body['active_tenant_id'] ??
                req.headers['x-tenant-id'] ??
                req.headers['X-Tenant-ID'] ??
                '')
            .toString()
            .trim();

    return {
      'uid': uid,
      'email': email,
      'name': name,
      'provider': providerId,
      'preferredTenantId': preferredTenantId,
    };
  }

  Future<Response> signUp(Request req) async {
    try {
      final user = await _verifyIdTokenFromBody(req);
      final data = await _svc.signUp(
        user['uid'] as String,
        name: user['name'] as String?,
        userEmail: user['email'] as String?,
      );
      return Response.ok(
        jsonEncode(
          successResponse(
            data: data,
            message: 'Signup successful. Please refresh your token to get custom claims.',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Future<Response> login(Request req) async {
    try {
      final user = await _verifyIdTokenFromBody(req);
      final data = await _svc.login(
        user['uid'] as String,
        preferredTenantId: user['preferredTenantId'] as String?,
      );
      return Response.ok(
        jsonEncode(successResponse(data: data, message: 'Login successful')),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Future<Response> googleSignIn(Request req) async {
    return _providerSignIn(req, 'google');
  }

  Future<Response> microsoftSignIn(Request req) async {
    return _providerSignIn(req, 'microsoft');
  }

  Future<Response> githubSignIn(Request req) async {
    return _providerSignIn(req, 'github');
  }

  Future<Response> forgotPassword(Request req) async {
    try {
      final data = jsonDecode(await req.readAsString());
      final email = (data['email'] ?? '').toString().trim();
      if (email.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }
      await _svc.sendPasswordReset(email);
      return Response.ok(
        jsonEncode({'message': 'Password reset link sent', 'email': email}),
        headers: {'Content-Type': 'application/json'},
      );
    } on PasswordResetEmailException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode({'error': e.message, 'code': e.code}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Future<Response> logout(Request req) async {
    try {
      final user = await _verifyIdTokenFromBody(req);
      final data = await _svc.logout(user['uid'] as String);
      return Response.ok(
        jsonEncode(successResponse(data: data, message: 'Logout successful')),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Future<Response> _providerSignIn(Request req, String provider) async {
    try {
      final user = await _verifyIdTokenFromBody(req);

      final data = await _svc.providerSignIn(
        user['uid'] as String,
        user['name'] as String,
        user['email'] as String,
        provider,
        preferredTenantId: user['preferredTenantId'] as String?,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: data,
            message: data['is_new_user'] == true
                ? '$provider sign-in successful. Please refresh your token to get custom claims.'
                : '$provider sign-in successful.',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      print('Provider sign-in error: $e');
      print('Stack trace: $stackTrace');
      return _errorResponse(e);
    }
  }

  Response _errorResponse(Object e) {
    print('Auth error: $e');
    return Response(
      _authErrorStatus(e),
      body: jsonEncode({'error': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

int _authErrorStatus(Object error) {
  final message = error.toString().toLowerCase();
  if (RegExp(
    r'connection[_ ]failed|failed to establish|remaining connection slots|too many connections|pg_use_reserved_connections|(?:sqlstate|severity\.fatal) 53300',
  ).hasMatch(message)) {
    return HttpStatus.serviceUnavailable;
  }
  if (RegExp(
    r'id token is required|verified email address is required|canonical user email is missing|missing uid',
  ).hasMatch(message)) {
    return HttpStatus.badRequest;
  }
  if (RegExp(r'token-verification-failed|invalid token|expired')
      .hasMatch(message)) {
    return HttpStatus.unauthorized;
  }
  if (message.contains('account deactivated') ||
      message.contains('access denied')) {
    return HttpStatus.forbidden;
  }
  return HttpStatus.internalServerError;
}
