import 'dart:async';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_role_policy.dart';
import 'package:dartcloudfunctions_core/entities/admin_user.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:postgres/postgres.dart';

class AdminService {
  final Connection _appDb;
  final LOGGING.Logger _logger = LOGGING.Logger('AdminService');

  AdminService(this._appDb);

  // ========================================================================
  // ADMIN USER MANAGEMENT
  // ========================================================================

  /// Get all admin users
  Future<List<AdminUser>> getAllAdminUsers() async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT user_id, email, display_name, photo_url, role, 
                 is_active, auto_provisioned, sso_provider,
                 last_signin_at, created_at, updated_at
          FROM admin_users
          ORDER BY created_at DESC
        '''),
      );

      return result.map((row) => AdminUser.fromMap(row.toColumnMap())).toList();
    } catch (e) {
      _logger.severe('Error getting all admin users: $e');
      rethrow;
    }
  }

  /// Get admin user by ID
  Future<AdminUser?> getAdminById(String userId) async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT user_id, email, display_name, photo_url, role,
                 is_active, auto_provisioned, sso_provider,
                 last_signin_at, created_at, updated_at
          FROM admin_users
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId},
      );

      if (result.isEmpty) return null;
      return AdminUser.fromMap(result.first.toColumnMap());
    } catch (e) {
      _logger.severe('Error getting admin by ID: $e');
      rethrow;
    }
  }

  /// Get admin user by email
  Future<AdminUser?> getAdminByEmail(String email) async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT user_id, email, display_name, photo_url, role,
                 is_active, auto_provisioned, sso_provider,
                 last_signin_at, created_at, updated_at
          FROM admin_users
          WHERE email = @email
        '''),
        parameters: {'email': email},
      );

      if (result.isEmpty) return null;
      return AdminUser.fromMap(result.first.toColumnMap());
    } catch (e) {
      _logger.severe('Error getting admin by email: $e');
      rethrow;
    }
  }

  /// Create admin user
  Future<AdminUser> createAdminUser({
    required String userId,
    required String email,
    required String displayName,
    String? photoUrl,
    required String role,
    bool autoProvisioned = false,
    String ssoProvider = 'google',
  }) async {
    try {
      final normalizedEmail = email.trim().toLowerCase();
      if (!normalizedEmail.endsWith('@aortem.io')) {
        throw Exception('Admin users must use @aortem.io email addresses');
      }
      if (!validAdminRoles.contains(role)) {
        throw Exception(
          'Invalid role: $role. Must be one of: ${validAdminRoles.join(", ")}',
        );
      }
      if (role == adminRoleSuperUser &&
          !isAllowedSuperUserEmail(normalizedEmail)) {
        throw Exception(
          'Super user role is restricted to allowlisted Aortem users.',
        );
      }

      await _appDb.execute(
        Sql.named('''
          INSERT INTO admin_users (
            user_id, email, display_name, photo_url, role,
            is_active, auto_provisioned, sso_provider,
            created_at, updated_at, last_signin_at
          ) VALUES (
            @userId, @email, @displayName, @photoUrl, @role,
            true, @autoProvisioned, @ssoProvider,
            NOW(), NOW(), NOW()
          )
        '''),
        parameters: {
          'userId': userId,
          'email': normalizedEmail,
          'displayName': displayName,
          'photoUrl': photoUrl,
          'role': role,
          'autoProvisioned': autoProvisioned,
          'ssoProvider': ssoProvider,
        },
      );

      _logger.info('Created admin user: $normalizedEmail with role: $role');

      final admin = await getAdminById(userId);
      return admin!;
    } catch (e) {
      _logger.severe('Error creating admin user: $e');
      rethrow;
    }
  }

  /// Update admin role
  Future<AdminUser?> updateAdminRole(String userId, String newRole) async {
    try {
      if (!validAdminRoles.contains(newRole)) {
        throw Exception(
          'Invalid role: $newRole. Must be one of: ${validAdminRoles.join(", ")}',
        );
      }
      if (newRole == adminRoleSuperUser) {
        final targetAdmin = await getAdminById(userId);
        if (targetAdmin == null ||
            !isAllowedSuperUserEmail(targetAdmin.email)) {
          throw Exception(
            'Super user role is restricted to allowlisted Aortem users.',
          );
        }
      }

      await _appDb.execute(
        Sql.named('''
          UPDATE admin_users
          SET role = @role, updated_at = NOW()
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId, 'role': newRole},
      );

      _logger.info('Updated admin role: $userId -> $newRole');

      return await getAdminById(userId);
    } catch (e) {
      _logger.severe('Error updating admin role: $e');
      rethrow;
    }
  }

  /// Deactivate admin user
  Future<AdminUser?> deactivateAdmin(String userId) async {
    try {
      await _appDb.execute(
        Sql.named('''
          UPDATE admin_users
          SET is_active = false, updated_at = NOW()
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId},
      );

      _logger.info('Deactivated admin user: $userId');

      return await getAdminById(userId);
    } catch (e) {
      _logger.severe('Error deactivating admin: $e');
      rethrow;
    }
  }

  /// Activate admin user
  Future<AdminUser?> activateAdmin(String userId) async {
    try {
      await _appDb.execute(
        Sql.named('''
          UPDATE admin_users
          SET is_active = true, updated_at = NOW()
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId},
      );

      _logger.info('Activated admin user: $userId');

      return await getAdminById(userId);
    } catch (e) {
      _logger.severe('Error activating admin: $e');
      rethrow;
    }
  }

  /// Update last sign-in
  Future<void> updateLastSignIn(String userId) async {
    try {
      await _appDb.execute(
        Sql.named('''
          UPDATE admin_users
          SET last_signin_at = NOW(), updated_at = NOW()
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId},
      );
    } catch (e) {
      _logger.warning('Error updating last sign-in: $e');
    }
  }

  /// Delete admin user (soft delete - deactivate instead)
  Future<bool> deleteAdmin(String userId) async {
    try {
      // Don't actually delete, just deactivate
      await deactivateAdmin(userId);
      return true;
    } catch (e) {
      _logger.severe('Error deleting admin: $e');
      return false;
    }
  }

  // ========================================================================
  // SESSION MANAGEMENT
  // ========================================================================

  /// Create admin session
  Future<Map<String, dynamic>> createAdminSession({
    required String userId,
    required String email,
  }) async {
    try {
      final sessionId = _generateSessionId();
      final expiresAt = DateTime.now().toUtc().add(Duration(hours: 8));

      await _appDb.execute(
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
          'userId': userId,
          'email': email,
          'expiresAt': expiresAt,
        },
      );

      _logger.info('Admin session created for $email');

      return {
        'sessionId': sessionId,
        'userId': userId,
        'email': email,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'expiresAt': expiresAt.toIso8601String(),
      };
    } catch (e) {
      _logger.severe('Error creating admin session: $e');
      rethrow;
    }
  }

  /// Update session activity
  Future<void> updateSessionActivity(String userId) async {
    try {
      await _appDb.execute(
        Sql.named('''
          UPDATE admin_sessions 
          SET last_activity = NOW() 
          WHERE user_id = @userId
        '''),
        parameters: {'userId': userId},
      );
    } catch (e) {
      _logger.warning('Error updating session activity: $e');
    }
  }

  /// Get session info
  Future<Map<String, dynamic>?> getSessionInfo(String userId) async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT * FROM admin_sessions 
          WHERE user_id = @userId 
          AND expires_at > NOW()
        '''),
        parameters: {'userId': userId},
      );

      return result.isNotEmpty ? result.first.toColumnMap() : null;
    } catch (e) {
      _logger.severe('Error getting session info: $e');
      return null;
    }
  }

  /// Get all active sessions
  Future<List<Map<String, dynamic>>> getActiveSessions() async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT 
            s.id, s.user_id, s.email, s.created_at, 
            s.expires_at, s.last_activity,
            u.display_name, u.role
          FROM admin_sessions s
          JOIN admin_users u ON s.user_id = u.user_id
          WHERE s.expires_at > NOW()
          ORDER BY s.last_activity DESC
        '''),
      );

      return result.map((row) => row.toColumnMap()).toList();
    } catch (e) {
      _logger.severe('Error getting active sessions: $e');
      return [];
    }
  }

  /// Invalidate session
  Future<void> invalidateSession(String userId) async {
    try {
      await _appDb.execute(
        Sql.named('DELETE FROM admin_sessions WHERE user_id = @userId'),
        parameters: {'userId': userId},
      );

      _logger.info('Session invalidated for user: $userId');
    } catch (e) {
      _logger.severe('Error invalidating session: $e');
      rethrow;
    }
  }

  /// Cleanup expired sessions
  Future<int> cleanupExpiredSessions() async {
    try {
      final result = await _appDb.execute(
        Sql.named('DELETE FROM admin_sessions WHERE expires_at < NOW()'),
      );

      final deletedCount = result.affectedRows;
      _logger.info('Cleaned up $deletedCount expired admin sessions');
      return deletedCount;
    } catch (e) {
      _logger.severe('Error cleaning up expired sessions: $e');
      return 0;
    }
  }

  // ========================================================================
  // STATISTICS
  // ========================================================================

  /// Get admin statistics
  Future<Map<String, dynamic>> getAdminStatistics() async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT 
            COUNT(*) as total_admins,
            COUNT(*) FILTER (WHERE is_active = true) as active_admins,
            COUNT(*) FILTER (WHERE role = 'viewer') as viewers,
            COUNT(*) FILTER (WHERE role = 'super_user') as super_users,
            COUNT(*) FILTER (WHERE role = 'admin') as admins,
            COUNT(*) FILTER (WHERE auto_provisioned = true) as auto_provisioned
          FROM admin_users
        '''),
      );

      if (result.isEmpty) {
        return {
          'totalAdmins': 0,
          'activeAdmins': 0,
          'viewers': 0,
          'superUsers': 0,
          'admins': 0,
          'autoProvisioned': 0,
        };
      }

      final row = result.first;
      return {
        'totalAdmins': row[0] as int,
        'activeAdmins': row[1] as int,
        'viewers': row[2] as int,
        'superUsers': row[3] as int,
        'admins': row[4] as int,
        'autoProvisioned': row[5] as int,
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      _logger.severe('Error getting admin statistics: $e');
      return {
        'error': e.toString(),
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    }
  }

  /// Get session statistics
  Future<Map<String, dynamic>> getSessionStatistics() async {
    try {
      final result = await _appDb.execute(
        Sql.named('''
          SELECT 
            COUNT(*) as total_sessions,
            COUNT(DISTINCT user_id) as unique_users,
            MAX(last_activity) as last_activity,
            MIN(created_at) as oldest_session
          FROM admin_sessions
          WHERE expires_at > NOW()
        '''),
      );

      if (result.isEmpty) {
        return {
          'totalSessions': 0,
          'uniqueUsers': 0,
          'lastActivity': null,
          'oldestSession': null,
        };
      }

      final row = result.first;
      return {
        'totalSessions': row[0] as int,
        'uniqueUsers': row[1] as int,
        'lastActivity': row[2]?.toString(),
        'oldestSession': row[3]?.toString(),
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      _logger.severe('Error getting session statistics: $e');
      return {
        'error': e.toString(),
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    }
  }

  // ========================================================================
  // HELPERS
  // ========================================================================

  /// Generate unique session ID
  String _generateSessionId() {
    return 'admin_sess_${DateTime.now().millisecondsSinceEpoch}_${(DateTime.now().microsecond % 1000).toString().padLeft(3, '0')}';
  }
}
