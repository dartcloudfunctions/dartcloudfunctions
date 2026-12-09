import 'dart:convert';
import 'dart:math';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:postgres/postgres.dart';

class AdminInvitationService {
  static const String adminInvitationTenantId = 'admin';
  static const Set<String> allowedRoles = {'admin', 'viewer'};

  final PostgresPool _pool;
  final AppConfiguration _config;
  final BrevoEmailService _emailService;

  AdminInvitationService(this._pool, this._config, this._emailService);

  Future<List<Map<String, dynamic>>> listPendingInvitations() async {
    final connection = await _pool.getUserConnection();
    final rows = await connection.execute(
      Sql.named('''
        SELECT id, email, role, invited_by, tenant_id, expires_at, created_at
        FROM user_invitations
        WHERE tenant_id = @tenantId
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
      '''),
      parameters: {'tenantId': adminInvitationTenantId},
    );

    return rows.map((row) => _serializeInvitation(row.toColumnMap())).toList();
  }

  Future<Map<String, dynamic>> createInvitation({
    required String email,
    required String role,
    required String inviterUserId,
    required String inviterName,
  }) async {
    final normalizedEmail = _normalizeEmail(email);
    final normalizedRole = _normalizeRole(role);
    final userConnection = await _pool.getUserConnection();
    final appConnection = await _pool.getAppConnection();

    await _ensureAdminDoesNotAlreadyExist(appConnection, normalizedEmail);
    await _ensureNoPendingInvitation(userConnection, normalizedEmail);

    final invitationId = _generateInviteId();
    final inviteToken = _generateInviteToken();
    final expiresAt = DateTime.now().toUtc().add(const Duration(days: 7));

    await userConnection.execute(
      Sql.named('''
        INSERT INTO user_invitations (
          id,
          email,
          token,
          role,
          invited_by,
          tenant_id,
          expires_at,
          created_at
        ) VALUES (
          @id,
          @email,
          @token,
          @role,
          @invitedBy,
          @tenantId,
          @expiresAt,
          NOW()
        )
      '''),
      parameters: {
        'id': invitationId,
        'email': normalizedEmail,
        'token': inviteToken,
        'role': normalizedRole,
        'invitedBy': inviterUserId,
        'tenantId': adminInvitationTenantId,
        'expiresAt': expiresAt,
      },
    );

    await _sendAdminInviteEmail(
      recipientEmail: normalizedEmail,
      inviterName: inviterName,
      role: normalizedRole,
      expiresAt: expiresAt,
    );

    return {
      'id': invitationId,
      'email': normalizedEmail,
      'role': normalizedRole,
      'invitedBy': inviterUserId,
      'tenantId': adminInvitationTenantId,
      'expiresAt': expiresAt.toIso8601String(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<Map<String, dynamic>> resendInvitation({
    required String email,
    required String inviterName,
  }) async {
    final normalizedEmail = _normalizeEmail(email);
    final connection = await _pool.getUserConnection();
    final pending = await _findPendingInvitation(connection, normalizedEmail);
    if (pending == null) {
      throw Exception('No pending admin invitation found for this email');
    }

    final newToken = _generateInviteToken();
    final newExpiresAt = DateTime.now().toUtc().add(const Duration(days: 7));

    final rows = await connection.execute(
      Sql.named('''
        UPDATE user_invitations
        SET token = @token,
            expires_at = @expiresAt
        WHERE id = @id
          AND accepted_at IS NULL
        RETURNING id, email, role, invited_by, tenant_id, expires_at, created_at
      '''),
      parameters: {
        'id': pending['id']?.toString(),
        'token': newToken,
        'expiresAt': newExpiresAt,
      },
    );

    if (rows.isEmpty) {
      throw Exception('No pending admin invitation found for this email');
    }

    final invitation = _serializeInvitation(rows.first.toColumnMap());
    await _sendAdminInviteEmail(
      recipientEmail: normalizedEmail,
      inviterName: inviterName,
      role: invitation['role']?.toString() ?? 'viewer',
      expiresAt: newExpiresAt,
    );

    return invitation;
  }

  Future<void> revokeInvitation(String email) async {
    final normalizedEmail = _normalizeEmail(email);
    final connection = await _pool.getUserConnection();

    final result = await connection.execute(
      Sql.named('''
        DELETE FROM user_invitations
        WHERE tenant_id = @tenantId
          AND LOWER(email) = @email
          AND accepted_at IS NULL
      '''),
      parameters: {
        'tenantId': adminInvitationTenantId,
        'email': normalizedEmail,
      },
    );

    if (result.affectedRows == 0) {
      throw Exception('No pending admin invitation found for this email');
    }
  }

  Future<void> _ensureAdminDoesNotAlreadyExist(
    Connection connection,
    String email,
  ) async {
    final existing = await connection.execute(
      Sql.named('''
        SELECT user_id
        FROM admin_users
        WHERE LOWER(email) = @email
          AND is_active = TRUE
        LIMIT 1
      '''),
      parameters: {'email': email},
    );

    if (existing.isNotEmpty) {
      throw Exception('This email already has active admin access');
    }
  }

  Future<void> _ensureNoPendingInvitation(
    Connection connection,
    String email,
  ) async {
    final existing = await _findPendingInvitation(connection, email);
    if (existing != null) {
      throw Exception(
        'An active admin invitation already exists for this email',
      );
    }
  }

  Future<Map<String, dynamic>?> _findPendingInvitation(
    Connection connection,
    String email,
  ) async {
    final rows = await connection.execute(
      Sql.named('''
        SELECT id, email, role, invited_by, tenant_id, expires_at, created_at
        FROM user_invitations
        WHERE tenant_id = @tenantId
          AND LOWER(email) = @email
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
        LIMIT 1
      '''),
      parameters: {'tenantId': adminInvitationTenantId, 'email': email},
    );

    if (rows.isEmpty) return null;
    return rows.first.toColumnMap();
  }

  Future<void> _sendAdminInviteEmail({
    required String recipientEmail,
    required String inviterName,
    required String role,
    required DateTime expiresAt,
  }) async {
    final inviteLink = _adminLoginUrl();
    await _emailService.sendInviteEmail(
      recipientEmail: recipientEmail,
      inviterName: inviterName,
      organizationName: 'DartCloudFunctions Admin',
      role: role,
      inviteLink: inviteLink,
      expiresAt: expiresAt,
    );
  }

  String _adminLoginUrl() {
    final baseUrl = _config.adminAppBaseUrl;
    if (baseUrl.isEmpty) {
      throw Exception(
        'Admin invitation email requires ADMIN_APP_BASE_URL to be configured',
      );
    }

    return '$baseUrl/auth/login';
  }

  String _normalizeEmail(String email) {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty) {
      throw Exception('Email is required');
    }
    if (!normalized.contains('@')) {
      throw Exception('A valid email address is required');
    }
    if (!normalized.endsWith('@aortem.io')) {
      throw Exception('Admin invitations require an @aortem.io email address');
    }
    return normalized;
  }

  String _normalizeRole(String role) {
    final normalized = role.trim().toLowerCase();
    if (!allowedRoles.contains(normalized)) {
      throw Exception('Invalid role. Must be one of: admin, viewer');
    }
    return normalized;
  }

  String _generateInviteToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _generateInviteId() {
    final random = Random.secure();
    final suffix = random.nextInt(999999).toString().padLeft(6, '0');
    return 'adm_inv_${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }

  Map<String, dynamic> _serializeInvitation(Map<String, dynamic> row) {
    return {
      'id': row['id']?.toString(),
      'email': row['email']?.toString(),
      'role': row['role']?.toString(),
      'invitedBy': row['invited_by']?.toString(),
      'tenantId': row['tenant_id']?.toString(),
      'expiresAt': _dateToIso(row['expires_at']),
      'createdAt': _dateToIso(row['created_at']),
    };
  }

  String? _dateToIso(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc().toIso8601String();
    return DateTime.tryParse(value.toString())?.toUtc().toIso8601String() ??
        value.toString();
  }
}
