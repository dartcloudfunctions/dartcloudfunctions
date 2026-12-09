import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/admin_auth/admin_role_policy.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:postgres/postgres.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

/// Admin Authentication Controller
/// Handles SSO/email-password validation + passwordless link issuance.
/// Invitation model: unified `user_invitations` table (role=admin only).
class AdminAuthController {
  static const String defaultAortemRole = 'viewer';

  final Connection _appDb;
  final Connection _userDb;
  final FirebaseAuth _auth;
  final LOGGING.Logger _logger = LOGGING.Logger('AdminAuthController');

  AdminAuthController(this._appDb, this._userDb, this._auth);

  // Public getters for routes
  Handler get ssoSignIn => _ssoSignIn;
  Handler get emailPasswordSignIn => _emailPasswordSignIn;
  Handler get sendPasswordlessLink => _sendPasswordlessLink;
  Handler get verifyPasswordlessLink => _verifyPasswordlessLink;

  Future<Response> _ssoSignIn(Request request) async {
    try {
      final payload = await request.readAsString();
      if (payload.isEmpty) return _errorResponse('Empty request body', 400);

      final body = jsonDecode(payload) as Map<String, dynamic>;
      final idToken = (body['idToken'] ?? '').toString().trim();
      if (idToken.isEmpty) {
        return _errorResponse('ID token is required', 400);
      }

      final decoded = await _auth.verifyIdToken(idToken);
      final uid = decoded['uid'] as String;

      String? email = _extractEmail(decoded);
      email ??= await _fetchEmailByUid(uid, decoded);
      if (email == null || email.isEmpty) {
        return _errorResponse('Could not resolve user email', 401);
      }

      final normalizedEmail = email.toLowerCase();
      final firebaseData = decoded['firebase'] as Map<String, dynamic>?;
      final provider =
          firebaseData?['sign_in_provider']?.toString().trim().isNotEmpty ==
              true
          ? firebaseData!['sign_in_provider'].toString()
          : 'unknown';
      final name =
          (decoded['name'] as String?) ??
          (decoded['displayName'] as String?) ??
          normalizedEmail.split('@').first;

      final isAortemEmail = normalizedEmail.endsWith('@aortem.io');
      if (!isAortemEmail) {
        return _errorResponse(
          'Access denied. Admin access requires an @aortem.io email.',
          403,
        );
      }

      final pendingInvite = await _getPendingAdminInvite(normalizedEmail);

      final adminCheck = await _appDb.execute(
        Sql.named('''
          SELECT user_id, email, display_name, role, is_active, auto_provisioned
          FROM admin_users
          WHERE user_id = @uid OR email = @email
          LIMIT 1
        '''),
        parameters: {'uid': uid, 'email': normalizedEmail},
      );

      final existing = adminCheck.isNotEmpty
          ? adminCheck.first.toColumnMap()
          : null;
      if (existing != null && existing['is_active'] == false) {
        return _errorResponse('Account is deactivated.', 403);
      }

      final adminUser = await _ensureAdminUser(
        uid: uid,
        email: normalizedEmail,
        name: name,
        photoUrl: decoded['picture'] as String?,
        provider: provider,
        assignedRole: pendingInvite?['role'] as String?,
        autoProvisioned: pendingInvite == null,
      );

      if (adminUser['role'] == 'super_user' &&
          !isAllowedSuperUserEmail(normalizedEmail)) {
        return _errorResponse(
          'Super user access is restricted to approved emails.',
          403,
        );
      }

      if (pendingInvite != null) {
        await _markInviteAccepted(pendingInvite['id'] as String, uid);
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Admin sign-in successful',
          'user': adminUser,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      _logger.severe('Admin sign-in error: $e\n$stackTrace');
      return _errorResponse('Authentication failed');
    }
  }

  Future<Response> _emailPasswordSignIn(Request request) async {
    try {
      return await _ssoSignIn(request);
    } catch (e) {
      _logger.severe('Email/password sign-in error: $e');
      return _errorResponse('Sign-in failed: $e');
    }
  }

  Future<Response> _sendPasswordlessLink(Request request) async {
    try {
      final body =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final email = (body['email'] ?? '').toString().trim().toLowerCase();

      if (email.isEmpty) {
        return _errorResponse('Email is required', 400);
      }

      final isAortemEmail = email.endsWith('@aortem.io');
      if (!isAortemEmail) {
        return _errorResponse(
          'Access denied. Only @aortem.io emails can request admin sign-in links.',
          403,
        );
      }

      final actionCodeSettings = ActionCodeSettings(
        url: 'http://localhost:5000/login',
        handleCodeInApp: false,
      );

      await _auth.sendSignInLinkToEmail(email, actionCode: actionCodeSettings);

      return Response.ok(
        jsonEncode({
          'success': true,
          'message':
              'Sign-in link sent to your email. Please check your inbox.',
          'email': email,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      _logger.severe('Send passwordless link error: $e $stackTrace');
      return _errorResponse('Failed to send sign-in link: $e');
    }
  }

  Future<Response> _verifyPasswordlessLink(Request request) async {
    try {
      return Response.ok(
        jsonEncode({
          'success': true,
          'message':
              'After clicking email link, Firebase client SDK signs you in. Then send idToken to /auth/sso endpoint.',
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse('Verification failed: $e');
    }
  }

  Future<Map<String, dynamic>?> _getPendingAdminInvite(String email) async {
    final result = await _userDb.execute(
      Sql.named('''
        SELECT id, email, role, token, tenant_id, expires_at
        FROM user_invitations
        WHERE LOWER(email) = @email
          AND LOWER(role) IN ('viewer', 'admin')
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
        LIMIT 1
      '''),
      parameters: {'email': email.toLowerCase()},
    );

    if (result.isEmpty) return null;
    final row = result.first;
    return {
      'id': row[0].toString(),
      'email': row[1]?.toString(),
      'role': row[2]?.toString(),
      'token': row[3]?.toString(),
      'tenant_id': row[4]?.toString(),
      'expires_at': row[5],
    };
  }

  Future<void> _markInviteAccepted(String invitationId, String uid) async {
    await _userDb.execute(
      Sql.named('''
        UPDATE user_invitations
        SET accepted_at = COALESCE(accepted_at, NOW()),
            accepted_by = COALESCE(accepted_by, @uid)
        WHERE id = @id
      '''),
      parameters: {'id': invitationId, 'uid': uid},
    );
  }

  Future<Map<String, dynamic>> _ensureAdminUser({
    required String uid,
    required String email,
    required String name,
    String? photoUrl,
    required String provider,
    String? assignedRole,
    bool autoProvisioned = true,
  }) async {
    final existingCheck = await _appDb.execute(
      Sql.named(
        'SELECT * FROM admin_users WHERE user_id = @uid OR email = @email',
      ),
      parameters: {'uid': uid, 'email': email},
    );

    if (existingCheck.isNotEmpty) {
      final row = existingCheck.first.toColumnMap();

      final currentRole = (row['role'] ?? '').toString();
      if (assignedRole != null &&
          currentRole != 'super_user' &&
          currentRole != assignedRole) {
        await _appDb.execute(
          Sql.named('''
            UPDATE admin_users
            SET role = @role, auto_provisioned = false, updated_at = NOW()
            WHERE user_id = @uid OR email = @email
          '''),
          parameters: {'uid': uid, 'email': email, 'role': assignedRole},
        );
      }

      await _appDb.execute(
        Sql.named('''
          UPDATE admin_users
          SET last_signin_at = NOW(), updated_at = NOW()
          WHERE user_id = @uid OR email = @email
        '''),
        parameters: {'uid': uid, 'email': email},
      );

      final refreshed = await _appDb.execute(
        Sql.named(
          'SELECT * FROM admin_users WHERE user_id = @uid OR email = @email LIMIT 1',
        ),
        parameters: {'uid': uid, 'email': email},
      );
      final out = refreshed.first.toColumnMap();
      return {
        'userId': out['user_id'],
        'email': out['email'],
        'displayName': out['display_name'],
        'role': out['role'],
        'isActive': out['is_active'],
      };
    }

    if (!email.endsWith('@aortem.io')) {
      throw ArgumentError('Admin users must use @aortem.io emails.');
    }

    final role =
        assignedRole ??
        (isAllowedSuperUserEmail(email) ? 'super_user' : defaultAortemRole);

    await _appDb.execute(
      Sql.named('''
        INSERT INTO admin_users (
          user_id, email, display_name, photo_url, role,
          is_active, auto_provisioned, sso_provider,
          created_at, updated_at, last_signin_at
        ) VALUES (
          @uid, @email, @name, @photo, @role,
          true, @autoProvisioned, @provider,
          NOW(), NOW(), NOW()
        )
      '''),
      parameters: {
        'uid': uid,
        'email': email,
        'name': name,
        'photo': photoUrl,
        'role': role,
        'autoProvisioned': autoProvisioned,
        'provider': provider,
      },
    );

    return {
      'userId': uid,
      'email': email,
      'displayName': name,
      'role': role,
      'isActive': true,
    };
  }

  String? _extractEmail(Map<String, dynamic> decoded) {
    final directEmail = decoded['email'] as String?;
    if (directEmail != null && directEmail.isNotEmpty) {
      return directEmail;
    }

    final firebaseMap = decoded['firebase'] as Map<String, dynamic>?;
    final identities = firebaseMap?['identities'] as Map<String, dynamic>?;

    if (identities != null) {
      final emailList = identities['email'] as List<dynamic>?;
      if (emailList != null && emailList.isNotEmpty) {
        final email = emailList.first.toString();
        if (email.isNotEmpty) return email;
      }

      for (final key in identities.keys) {
        final values = identities[key] as List<dynamic>?;
        if (values != null && values.isNotEmpty) {
          final value = values.first.toString();
          if (value.contains('@')) return value;
        }
      }
    }

    final claimsMap = decoded['claims'] as Map<String, dynamic>?;
    final claimsEmail = claimsMap?['email'] as String?;
    if (claimsEmail != null && claimsEmail.isNotEmpty) {
      return claimsEmail;
    }

    return null;
  }

  // Keep signature for compatibility with existing flow; fallback is token-only.
  Future<String?> _fetchEmailByUid(
    String uid,
    Map<String, dynamic> decoded,
  ) async {
    final user = await _auth.getUserByUid(uid);
    if (user == null) {
      return null;
    }

    final directEmail = user.email?.trim();
    if (directEmail != null && directEmail.isNotEmpty) {
      return directEmail;
    }

    final providerEmail = user.providerUserInfo
        ?.map((info) => info.email?.trim())
        .whereType<String>()
        .firstWhere((email) => email.isNotEmpty, orElse: () => '');

    return providerEmail != null && providerEmail.isNotEmpty
        ? providerEmail
        : null;
  }

  Response _errorResponse(String message, [int statusCode = 500]) {
    return Response(
      statusCode,
      body: jsonEncode({'success': false, 'error': message}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
