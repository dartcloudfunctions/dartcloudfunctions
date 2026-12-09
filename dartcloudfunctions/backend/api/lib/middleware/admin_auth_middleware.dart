/// Admin Auth Middleware for DartCloudFunctions
/// Invitation-aware SSO: uses unified user_invitations for admin onboarding.
/// Location: api/lib/middleware/admin_auth_middleware.dart
import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_role_policy.dart';
import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:postgres/postgres.dart';

const String _defaultAortemRole = 'viewer';

Middleware authenticateAdminToken(
  PostgresPool dbPool,
  AppConfiguration config,
) {
  final authService = AuthService(Future.value(config), dbPool);

  return (Handler innerHandler) {
    return (Request request) async {
      final authHeader =
          request.headers['authorization'] ?? request.headers['Authorization'];
      if (authHeader == null || authHeader.trim().isEmpty) {
        return Response.unauthorized(
          jsonEncode({'error': 'Missing Authorization header'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final normalizedAuthHeader = authHeader.trim();
      final bearerMatch = RegExp(
        r'^Bearer\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(normalizedAuthHeader);

      final token = (bearerMatch?.group(1) ?? normalizedAuthHeader).trim();

      // Pre-validate JWT format (3 dot-separated segments)
      if (token.split('.').length != 3) {
        return Response.unauthorized(
          jsonEncode({'error': 'Invalid token format'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      late final Request authenticatedRequest;
      try {
        final auth = FirebaseApp.instance.getAuth();

        // 1️⃣ Verify Firebase token
        final decodedToken = await auth.verifyIdToken(token);
        final uid =
            decodedToken['uid']?.toString() ??
            decodedToken['user_id']?.toString() ??
            decodedToken['sub']?.toString();
        if (uid == null || uid.isEmpty) {
          throw Exception('Missing uid/user_id/sub in decoded Firebase token');
        }

        // 2️⃣ Use the shared auth email resolver so admin auth matches normal auth.
        final providerId = extractSignInProvider(decodedToken);
        final email = await authService.resolveVerifiedEmail(uid, decodedToken);

        // 3️⃣ Hard fail if still no email
        if (email == null || email.isEmpty) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Email required',
              'message': 'Admin access requires a valid email address',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        // 5️⃣ Extract name
        final name =
            decodedToken['name'] as String? ??
            decodedToken['displayName'] as String? ??
            email.split('@').first;

        final normalizedEmail = email.toLowerCase();
        final isAortemEmail = normalizedEmail.endsWith('@aortem.io');
        if (!isAortemEmail) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Access Denied',
              'message':
                  'Admin access is restricted to @aortem.io email addresses',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        // 6️⃣ Check admin_users table
        final userDb = await dbPool.getUserConnection();
        final appDb = await dbPool.getAppConnection();
        final adminCheck = await appDb.execute(
          Sql.named('''
            SELECT user_id, email, display_name, role, is_active,
                   auto_provisioned, sso_provider
            FROM admin_users
            WHERE user_id = @uid OR LOWER(email) = @emailLower
          '''),
          parameters: {'uid': uid, 'emailLower': normalizedEmail},
        );

        Map adminUser;
        bool isNewAdmin = false;

        if (adminCheck.isEmpty) {
          // 7️⃣ Check for pending invitation BEFORE auto-provisioning
          String? assignedRole;
          bool fromInvitation = false;

          final pendingInvite = await _checkPendingInvitation(userDb, email);
          if (pendingInvite != null) {
            // Accept invitation — assign invited role
            assignedRole = pendingInvite['role'] as String;
            fromInvitation = true;

            // Mark invitation as accepted
            await userDb.execute(
              Sql.named('''
                UPDATE user_invitations
                SET accepted_at = NOW(),
                    accepted_by = @uid
                WHERE id = @invId
                  AND accepted_at IS NULL
              '''),
              parameters: {'uid': uid, 'invId': pendingInvite['id']},
            );
          } else {
            // No invitation — auto-provision @aortem.io
            assignedRole = isAllowedSuperUserEmail(normalizedEmail)
                ? 'super_user'
                : _defaultAortemRole;
          }

          // Create admin user
          await appDb.execute(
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
              'photo': decodedToken['picture'] as String?,
              'role': assignedRole,
              'autoProvisioned': !fromInvitation,
              'provider': providerId ?? 'password',
            },
          );

          adminUser = {
            'userId': uid,
            'email': email,
            'displayName': name,
            'role': assignedRole,
            'isActive': true,
            'autoProvisioned': !fromInvitation,
            'ssoProvider': providerId ?? 'password',
          };
          isNewAdmin = true;
        } else {
          final row = adminCheck.first.toColumnMap();

          if (row['is_active'] != true) {
            return Response.forbidden(
              jsonEncode({
                'error': 'Account Deactivated',
                'message': 'Your admin account has been deactivated',
              }),
              headers: {'Content-Type': 'application/json'},
            );
          }
          if (row['role'] == 'super_user' && !isAllowedSuperUserEmail(email)) {
            return Response.forbidden(
              jsonEncode({
                'error': 'Access Denied',
                'message': 'Super user access is restricted to approved emails',
              }),
              headers: {'Content-Type': 'application/json'},
            );
          }

          // Check if existing user has a pending invitation for role upgrade
          final pendingInvite = await _checkPendingInvitation(userDb, email);
          if (pendingInvite != null) {
            final invitedRole = pendingInvite['role'] as String;
            final currentRole = row['role'] as String;

            final currentLevel = adminRoleLevel(currentRole);
            final invitedLevel = adminRoleLevel(invitedRole);

            if (invitedLevel > currentLevel) {
              await appDb.execute(
                Sql.named('''
                  UPDATE admin_users 
                  SET role = @role, auto_provisioned = false, updated_at = NOW()
                  WHERE user_id = @uid
                '''),
                parameters: {'uid': uid, 'role': invitedRole},
              );
              row['role'] = invitedRole;
              row['auto_provisioned'] = false;
            }

            // Mark invitation as accepted
            await userDb.execute(
              Sql.named('''
                UPDATE user_invitations
                SET accepted_at = NOW(),
                    accepted_by = @uid
                WHERE id = @invId
                  AND accepted_at IS NULL
              '''),
              parameters: {'uid': uid, 'invId': pendingInvite['id']},
            );
          }

          adminUser = {
            'userId': row['user_id'],
            'email': row['email'],
            'displayName': row['display_name'],
            'role': row['role'],
            'isActive': row['is_active'],
            'autoProvisioned': row['auto_provisioned'],
            'ssoProvider': row['sso_provider'],
          };

          // Non-blocking last sign-in update
          appDb.execute(
            Sql.named(
              'UPDATE admin_users SET last_signin_at = NOW(), updated_at = NOW() WHERE user_id = @uid',
            ),
            parameters: {'uid': uid},
          );
        }

        // 8️⃣ Upsert session
        if (adminUser['role'] == 'super_user' &&
            !isAllowedSuperUserEmail(email)) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Access Denied',
              'message': 'Super user access is restricted to approved emails',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        await _upsertAdminSession(appDb, adminUser);

        // 9️⃣ Build enriched context
        final adminContext = {
          ...decodedToken,
          'userId': uid,
          'email': email,
          'displayName': name,
          'role': adminUser['role'],
          'isActive': adminUser['isActive'],
          'provider': providerId,
          'isNewAdmin': isNewAdmin,
          'isSuperUser': adminUser['role'] == 'super_user',
        };

        authenticatedRequest = request.change(context: adminContext);
      } catch (e, stackTrace) {
        // Log only in debug; avoid leaking stack traces in production
        assert(() {
          print('Admin auth middleware error: $e\n$stackTrace');
          return true;
        }());
        return Response.unauthorized(
          jsonEncode({
            'error': 'Invalid or expired token',
            'details': e.toString(),
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }
      // Business-handler failures belong to the outer error middleware,
      // not the authentication-denial catch above.
      return innerHandler(authenticatedRequest);
    };
  };
}

/// Check for a pending admin-capable invitation by email.
Future<Map<String, dynamic>?> _checkPendingInvitation(
  Connection userDb,
  String email,
) async {
  try {
    final result = await userDb.execute(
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
      'id': row[0],
      'email': row[1],
      'role': row[2]?.toString().trim().toLowerCase(),
      'token': row[3],
      'tenantId': row[4],
      'expiresAt': row[5],
    };
  } catch (e) {
    return null;
  }
}

Future<void> _upsertAdminSession(Connection appDb, Map adminUser) async {
  try {
    final sessionId = _generateSessionId();
    final expiresAt = DateTime.now().toUtc().add(Duration(hours: 8));

    await appDb.execute(
      Sql.named('''
        INSERT INTO admin_sessions (
          id, user_id, email, created_at, expires_at, last_activity
        ) VALUES (
          @id, @userId, @email, NOW(), @expiresAt, NOW()
        )
        ON CONFLICT (user_id) DO UPDATE SET
          created_at = NOW(),
          expires_at = @expiresAt,
          last_activity = NOW()
      '''),
      parameters: {
        'id': sessionId,
        'userId': adminUser['userId'],
        'email': adminUser['email'],
        'expiresAt': expiresAt,
      },
    );
  } catch (_) {
    // Non-fatal: session upsert failure shouldn't block auth
  }
}

String _generateSessionId() {
  return 'admin_sess_${DateTime.now().millisecondsSinceEpoch}_'
      '${(DateTime.now().microsecond % 1000).toString().padLeft(3, '0')}';
}
