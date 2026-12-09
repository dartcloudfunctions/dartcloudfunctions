import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/shared/tenant_summary_serializer.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_api/modules/users/team_role_policy.dart';
import 'package:dartcloudfunctions_core/entities/connected_device_model.dart';
import 'package:dartcloudfunctions_core/entities/organization.dart';
import 'package:dartcloudfunctions_core/entities/user.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/firebase_admin_helper.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:postgres/postgres.dart';

class UserService {
  final AvatarService _avatarService;
  final FirebaseAuth _firebaseAuth;
  final PostgresPool dbPool;
  final BrevoEmailService _emailService;
  final AppConfiguration _config;
  late final FirebaseAdminHelper _adminHelper;

  UserService(
    this._avatarService,
    this._firebaseAuth,
    this.dbPool,
    this._emailService,
    this._config,
  ) {
    _adminHelper = FirebaseAdminHelper(_firebaseAuth);
  }

  String? _resolveTenantId(UserModel? user) {
    return user?.tenantId ?? user?.organizationId;
  }

  Map<String, dynamic> _normalizeSubscriptionSnapshot(Object? subscription) {
    final normalized = <String, dynamic>{
      'plan': 'none',
      'status': 'inactive',
      'billingCycle': 'annual',
      'trialEndDate': null,
      'externalId': null,
      'canceledAt': null,
    };

    Map<String, dynamic>? payload;
    if (subscription is String && subscription.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(subscription);
        if (decoded is Map) {
          payload = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        payload = null;
      }
    } else if (subscription is Map) {
      payload = Map<String, dynamic>.from(subscription);
    }

    if (payload == null) {
      return normalized;
    }

    normalized.addAll(payload);

    if ((normalized['plan']?.toString().trim() ?? '').isEmpty) {
      normalized['plan'] = 'none';
    }
    if ((normalized['status']?.toString().trim() ?? '').isEmpty) {
      normalized['status'] = 'inactive';
    }
    if ((normalized['billingCycle']?.toString().trim() ?? '').isEmpty) {
      normalized['billingCycle'] = 'annual';
    }

    return normalized;
  }

  String _buildInviteLink(String token) {
    return '${_config.requiredPublicAppBaseUrl}/accept-invite?token=$token';
  }

  Future<bool> _usersHasTenantIdColumn(Connection connection) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'tenant_id'
        LIMIT 1
      '''),
    );
    return result.isNotEmpty;
  }

  Future<int> _countActiveOwnersInTenant(
    Connection connection,
    String tenantId,
  ) async {
    final ownerCountResult = await connection.execute(
      Sql.named('''
        SELECT COUNT(*) AS owner_count
        FROM tenant_users tu
        JOIN users u ON u.id = tu.user_id
        WHERE tu.tenant_id = @tenantId
          AND tu.role = 'owner'
          AND u.is_active = TRUE
      '''),
      parameters: {'tenantId': tenantId},
    );

    final ownerCountValue = ownerCountResult.first.toColumnMap()['owner_count'];
    return int.tryParse(ownerCountValue.toString()) ?? 0;
  }

  String _normalizeTenantRole(String role) {
    const allowed = {'owner', 'admin', 'editor', 'viewer'};
    final normalized = role.trim().toLowerCase();
    if (!allowed.contains(normalized)) {
      throw Exception(
        'Invalid role. Must be one of: owner, admin, editor, viewer',
      );
    }
    return normalized;
  }

  Future<int?> _getUserIdByUid(Connection connection, String uid) async {
    final result = await connection.execute(
      Sql.named('SELECT id FROM users WHERE uid = @uid LIMIT 1'),
      parameters: {'uid': uid},
    );
    if (result.isEmpty) return null;
    return result.first.toColumnMap()['id'] as int?;
  }

  Future<Map<String, dynamic>?> _getUserRowByEmail(
    Connection connection,
    String email,
  ) async {
    final result = await connection.execute(
      Sql.named('SELECT * FROM users WHERE LOWER(email) = @email LIMIT 1'),
      parameters: {'email': email.trim().toLowerCase()},
    );
    if (result.isEmpty) return null;
    return result.first.toColumnMap();
  }

  Future<UserModel?> _getUserByUidOnConnection(
    Connection connection,
    String uid,
  ) async {
    final result = await connection.execute(
      Sql.named('SELECT * FROM users WHERE uid = @uid LIMIT 1'),
      parameters: {'uid': uid},
    );

    if (result.isEmpty) return null;
    return UserModel.fromJson(result.first.toColumnMap());
  }

  Future<Map<String, dynamic>?> _getTenantMembershipRow(
    Connection connection, {
    required int userId,
    required String tenantId,
  }) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT tenant_id, user_id, role, joined_at
        FROM tenant_users
        WHERE tenant_id = @tenantId
          AND user_id = @userId
        LIMIT 1
      '''),
      parameters: {'tenantId': tenantId, 'userId': userId},
    );
    if (result.isEmpty) return null;
    return result.first.toColumnMap();
  }

  Future<void> _upsertTenantMembership(
    Connection connection, {
    required int userId,
    required String tenantId,
    required String role,
  }) async {
    await connection.execute(
      Sql.named('''
        INSERT INTO tenant_users (
          tenant_id,
          user_id,
          role,
          joined_at,
          created_at,
          updated_at
        ) VALUES (
          @tenantId,
          @userId,
          @role,
          NOW(),
          NOW(),
          NOW()
        )
        ON CONFLICT (tenant_id, user_id)
        DO UPDATE SET
          role = EXCLUDED.role,
          updated_at = NOW()
      '''),
      parameters: {
        'tenantId': tenantId,
        'userId': userId,
        'role': _normalizeTenantRole(role),
      },
    );
  }

  Future<int> _countMembershipsForUser(
    Connection connection,
    int userId,
  ) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT COUNT(*) AS membership_count
        FROM tenant_users
        WHERE user_id = @userId
      '''),
      parameters: {'userId': userId},
    );
    final countValue = result.first.toColumnMap()['membership_count'];
    return int.tryParse(countValue.toString()) ?? 0;
  }

  Future<String?> _firstTenantMembershipForUser(
    Connection connection,
    int userId,
  ) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT tenant_id
        FROM tenant_users
        WHERE user_id = @userId
        ORDER BY joined_at ASC
        LIMIT 1
      '''),
      parameters: {'userId': userId},
    );
    if (result.isEmpty) return null;
    return result.first.toColumnMap()['tenant_id']?.toString();
  }

  Future<List<Map<String, dynamic>>> _loadTenantMembershipRows(
    Connection connection,
    int userId,
  ) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT tenant_id, role, joined_at
        FROM tenant_users
        WHERE user_id = @userId
        ORDER BY joined_at ASC
      '''),
      parameters: {'userId': userId},
    );

    return result.map((row) => row.toColumnMap()).toList();
  }

  Future<void> _deleteTenantMembership(
    Connection connection, {
    required int userId,
    required String tenantId,
  }) async {
    await connection.execute(
      Sql.named('''
        DELETE FROM tenant_users
        WHERE tenant_id = @tenantId
          AND user_id = @userId
      '''),
      parameters: {'tenantId': tenantId, 'userId': userId},
    );
  }

  Future<T> _runInTransaction<T>(
    Connection connection,
    Future<T> Function() action,
  ) async {
    await connection.execute('BEGIN');
    try {
      final result = await action();
      await connection.execute('COMMIT');
      return result;
    } catch (_) {
      try {
        await connection.execute('ROLLBACK');
      } catch (rollbackError) {
        print('Failed to rollback transaction: $rollbackError');
      }
      rethrow;
    }
  }

  Future<String?> _membershipRoleForUser(
    Connection connection, {
    required int userId,
    required String tenantId,
    required String uid,
  }) async {
    final membership = await _getTenantMembershipRow(
      connection,
      userId: userId,
      tenantId: tenantId,
    );
    if (membership == null) {
      return null;
    }

    final ownerUid = await _getTenantOwnerUid(tenantId);
    if (ownerUid == uid) {
      return 'owner';
    }

    return membership['role']?.toString();
  }

  Future<List<Map<String, dynamic>>> getUsers() async {
    try {
      final connection = await dbPool.getUserConnection();
      final hasTenantIdColumn = await _usersHasTenantIdColumn(connection);

      final result = await connection.execute(
        hasTenantIdColumn
            ? '''
              SELECT
                id,
                uid,
                email,
                display_name,
                role,
                user_type,
                is_active,
                photo_url,
                timezone,
                language,
                preferences,
                metadata,
                last_sign_in_at,
                created_at,
                updated_at,
                tenant_id,
                organization_id,
                parent_user_id,
                phone
              FROM users
              ORDER BY created_at DESC
              '''
            : '''
              SELECT
                id,
                uid,
                email,
                display_name,
                role,
                user_type,
                is_active,
                photo_url,
                timezone,
                language,
                preferences,
                metadata,
                last_sign_in_at,
                created_at,
                updated_at,
                organization_id,
                parent_user_id,
                phone
              FROM users
              ORDER BY created_at DESC
              ''',
      );

      return result.map((row) {
        final userMap = row.toColumnMap();
        if (userMap['created_at'] is DateTime) {
          userMap['created_at'] = (userMap['created_at'] as DateTime)
              .toIso8601String();
        }
        if (userMap['updated_at'] is DateTime) {
          userMap['updated_at'] = (userMap['updated_at'] as DateTime)
              .toIso8601String();
        }
        if (userMap['last_sign_in_at'] is DateTime) {
          userMap['last_sign_in_at'] = (userMap['last_sign_in_at'] as DateTime)
              .toIso8601String();
        }
        userMap['tenant_id'] =
            userMap['tenant_id'] ?? userMap['organization_id'];
        return userMap;
      }).toList();
    } catch (e, st) {
      print('Error fetching users: $e\n$st');
      throw Exception('Error fetching users: $e');
    }
  }

  Future<UserModel?> getUserByUid(String uid) async {
    final connection = await dbPool.getUserConnection();
    final result = await connection.execute(
      Sql.named('SELECT * FROM users WHERE uid = @uid'),
      parameters: {'uid': uid},
    );

    if (result.isEmpty) return null;
    return UserModel.fromJson(result.first.toColumnMap());
  }

  Future<Map<String, dynamic>?> getTenantForUser(
    String uid, {
    String? tenantId,
  }) async {
    String? resolvedTenantId = tenantId?.trim();
    if (resolvedTenantId == null || resolvedTenantId.isEmpty) {
      final userConnection = await dbPool.getUserConnection();
      final hasTenantIdColumn = await _usersHasTenantIdColumn(userConnection);

      final tenantLinkResult = await userConnection.execute(
        Sql.named(
          hasTenantIdColumn
              ? '''
                SELECT COALESCE(tenant_id, organization_id) AS tenant_id
                FROM users
                WHERE uid = @uid
                LIMIT 1
                '''
              : '''
                SELECT organization_id AS tenant_id
                FROM users
                WHERE uid = @uid
                LIMIT 1
                ''',
        ),
        parameters: {'uid': uid},
      );

      if (tenantLinkResult.isEmpty) return null;
      resolvedTenantId = tenantLinkResult.first
          .toColumnMap()['tenant_id']
          ?.toString();
    }

    final tenantIdValue = resolvedTenantId?.trim();
    if (tenantIdValue == null || tenantIdValue.isEmpty) return null;

    return getTenantSummaryById(tenantIdValue);
  }

  Future<Map<String, dynamic>?> getTenantSummaryById(String tenantId) async {
    final tenantIdValue = tenantId.trim();
    if (tenantIdValue.isEmpty) return null;

    final appConnection = await dbPool.getAppConnection();
    final tenantResult = await appConnection.execute(
      Sql.named('''
        SELECT id, name, owner_id, subscription, created_at, updated_at
        FROM public.tenants
        WHERE id = @tenantId
        LIMIT 1
      '''),
      parameters: {'tenantId': tenantIdValue},
    );

    if (tenantResult.isEmpty) return null;

    final map = tenantResult.first.toColumnMap();
    final summary = serializeTenantSummary({
      'id': map['id'],
      'name': map['name'],
      'owner_id': map['owner_id'],
      'description': null,
      'website': null,
      'logo_url': null,
      'settings': const <String, dynamic>{},
      'created_at': map['created_at'],
      'updated_at': map['updated_at'],
    });
    summary['subscription'] = _normalizeSubscriptionSnapshot(
      map['subscription'],
    );
    return summary;
  }

  Future<List<Map<String, dynamic>>> getUserTenantMemberships(
    String uid,
  ) async {
    final connection = await dbPool.getUserConnection();
    final user = await getUserByUid(uid);
    if (user == null) {
      return const [];
    }

    final canonicalTenantId = _resolveTenantId(user);
    if (canonicalTenantId != null && canonicalTenantId.isNotEmpty) {
      await _upsertTenantMembership(
        connection,
        userId: user.id,
        tenantId: canonicalTenantId,
        role: user.role,
      );
    }

    final membershipRows = await _loadTenantMembershipRows(connection, user.id);
    final memberships = <Map<String, dynamic>>[];

    for (final row in membershipRows) {
      final tenantId = row['tenant_id']?.toString();
      if (tenantId == null || tenantId.isEmpty) {
        continue;
      }

      final tenant = await getTenantForUser(uid, tenantId: tenantId);
      final ownerUid = await _getTenantOwnerUid(tenantId);
      memberships.add({
        'tenant_id': tenantId,
        'tenant_name': tenant?['name']?.toString(),
        'subscription': _normalizeSubscriptionSnapshot(tenant?['subscription']),
        'role': _normalizeTenantRole(
          ownerUid == uid ? 'owner' : row['role']?.toString() ?? 'viewer',
        ),
        'joined_at': (row['joined_at'] as DateTime?)?.toIso8601String(),
        'owner_id': ownerUid,
      });
    }

    return memberships;
  }

  // Backward-compatible alias for callers that still use "organization" naming.
  Future<Organization?> getOrganizationForUser(String uid) async {
    final tenant = await getTenantForUser(uid);
    if (tenant == null) return null;
    return Organization.fromJson(tenant);
  }

  Future<UserModel?> updateUserProfile(
    String uid,
    Map<String, dynamic> data,
  ) async {
    final connection = await dbPool.getUserConnection();

    final updates = <String>[];
    final params = <String, dynamic>{'uid': uid};

    if (data.containsKey('display_name')) {
      updates.add('display_name=@display_name');
      params['display_name'] = data['display_name'];
    }
    if (data.containsKey('phone')) {
      updates.add('phone=@phone');
      params['phone'] = data['phone'];
    }
    if (data.containsKey('language')) {
      updates.add('language=@language');
      params['language'] = data['language'];
    }
    if (data.containsKey('email')) {
      updates.add('email=@email');
      params['email'] = data['email'];
    }

    if (updates.isEmpty) return await getUserByUid(uid);

    final query = 'UPDATE users SET ${updates.join(', ')} WHERE uid=@uid';
    await connection.execute(Sql.named(query), parameters: params);

    return await getUserByUid(uid);
  }

  Future<String> uploadAvatar({
    required String tenantId,
    required String userId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    final existingUser = await getUserByUid(userId);
    if (existingUser?.photoUrl != null && existingUser!.photoUrl!.isNotEmpty) {
      try {
        await _avatarService.deleteObject(existingUser.photoUrl!);
      } catch (_) {}
    }

    final uploadResult = await _avatarService.uploadAvatar(
      tenantId: tenantId,
      userId: userId,
      bytes: bytes,
      contentType: contentType,
    );

    final objectPath = uploadResult['objectPath'] as String;

    final connection = await dbPool.getUserConnection();
    await connection.execute(
      Sql.named('UPDATE users SET photo_url=@photoUrl WHERE uid=@uid'),
      parameters: {'photoUrl': objectPath, 'uid': userId},
    );

    return objectPath;
  }

  Future<Map<String, dynamic>?> getAvatarBytes(String userId) async {
    final connection = await dbPool.getUserConnection();

    final result = await connection.execute(
      Sql.named('SELECT photo_url FROM users WHERE uid=@uid'),
      parameters: {'uid': userId},
    );

    if (result.isEmpty) return null;

    final objectPath = result.first[0] as String?;
    if (objectPath == null || objectPath.isEmpty) return null;

    final exists = await _avatarService.objectExists(objectPath);
    if (!exists) return null;

    return await _avatarService.getAvatarBytes(objectPath);
  }

  Future<void> deleteAvatar(String userId) async {
    final connection = await dbPool.getUserConnection();

    final result = await connection.execute(
      Sql.named('SELECT photo_url FROM users WHERE uid=@uid'),
      parameters: {'uid': userId},
    );

    if (result.isNotEmpty) {
      final objectPath = result.first[0] as String?;
      if (objectPath != null && objectPath.isNotEmpty) {
        try {
          await _avatarService.deleteObject(objectPath);
        } catch (_) {}
      }
    }

    await connection.execute(
      Sql.named('UPDATE users SET photo_url=NULL WHERE uid=@uid'),
      parameters: {'uid': userId},
    );
  }

  Future<void> deleteUser(String userId) async {
    final userRows = await dbPool.queryUser(
      'SELECT * FROM users WHERE uid = @uid LIMIT 1',
      substitutionValues: {'uid': userId},
    );
    if (userRows.isEmpty) return;
    final user = UserModel.fromJson(userRows.first);

    try {
      await _firebaseAuth.deleteUserByUid(userId);
    } on FirebaseAuthException catch (e) {
      if (!_isFirebaseUserNotFound(e)) {
        rethrow;
      }
    }

    if (user.photoUrl != null && user.photoUrl!.isNotEmpty) {
      try {
        await _avatarService.deleteObject(user.photoUrl!);
      } catch (_) {}
    }

    await dbPool.queryUser(
      'DELETE FROM connected_devices WHERE user_id = @uid',
      substitutionValues: {'uid': userId},
    );
    await dbPool.queryUser(
      'DELETE FROM user_product_tours WHERE user_id = @uid',
      substitutionValues: {'uid': userId},
    );
    await dbPool.queryUser(
      'DELETE FROM tenant_users WHERE user_id = @userId',
      substitutionValues: {'userId': user.id},
    );
    await dbPool.queryUser(
      'DELETE FROM users WHERE uid = @uid',
      substitutionValues: {'uid': userId},
    );
  }

  bool _isFirebaseUserNotFound(FirebaseAuthException error) {
    final code = error.code.toLowerCase();
    final message = error.message.toLowerCase();
    return code.contains('user-not-found') ||
        code.contains('user_not_found') ||
        message.contains('user not found') ||
        message.contains('user_not_found');
  }

  Future<void> deactivateUser(String userId) async {
    final connection = await dbPool.getUserConnection();
    await connection.execute(
      Sql.named('UPDATE users SET is_active=false WHERE uid=@uid'),
      parameters: {'uid': userId},
    );
  }

  Future<void> reactivateUser(String userId) async {
    final connection = await dbPool.getUserConnection();
    await connection.execute(
      Sql.named('UPDATE users SET is_active=true WHERE uid=@uid'),
      parameters: {'uid': userId},
    );
  }

  Future<void> changePassword(String uid, String newPassword) async {
    try {
      await _firebaseAuth.updateUserPasswordByUid(uid, newPassword);
    } catch (e, stack) {
      throw Exception('Firebase Password Update Failed: $e $stack');
    }
  }

  Future<List<ConnectedDevice>> getConnectedDevices(String uid) async {
    final connection = await dbPool.getUserConnection();

    try {
      final results = await connection.execute(
        Sql.named(
          'SELECT * FROM connected_devices WHERE user_id = @uid ORDER BY last_active DESC',
        ),
        parameters: {'uid': uid},
      );
      return results
          .map((row) => ConnectedDevice.fromDbRow(row.toColumnMap()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> revokeDevice(String uid, String deviceId) async {
    final connection = await dbPool.getUserConnection();

    await connection.execute(
      Sql.named(
        'DELETE FROM connected_devices WHERE id = @id AND user_id = @uid',
      ),
      parameters: {'id': deviceId, 'uid': uid},
    );
  }

  String _generateInviteToken() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  String _normalizeInviteRole(String role) {
    final normalized = role.trim().toLowerCase();
    const allowed = {'admin', 'editor', 'viewer'};
    if (!allowed.contains(normalized)) {
      throw Exception('Invalid role. Allowed roles: admin, editor, viewer');
    }
    return normalized;
  }

  String _generateInviteId() {
    final random = Random.secure();
    final suffix = random.nextInt(999999).toString().padLeft(6, '0');
    return 'usr_inv_${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }

  UserModel _invitationToPendingUser(Map<String, dynamic> invitationRow) {
    final createdAt =
        invitationRow['created_at'] as DateTime? ?? DateTime.now().toUtc();
    final tenantId =
        invitationRow['tenant_id']?.toString() ??
        invitationRow['organization_id']?.toString();
    final idValue = invitationRow['id']?.toString() ?? '';

    return UserModel(
      id: 0,
      uid: 'invited_$idValue',
      email: invitationRow['email']?.toString(),
      displayName: 'Pending User',
      role: invitationRow['role']?.toString() ?? 'viewer',
      userType: 'user',
      isActive: false,
      createdAt: createdAt,
      updatedAt: createdAt,
      tenantId: tenantId,
      organizationId: tenantId,
      preferences: const {},
      metadata: const {},
    );
  }

  Future<Map<String, dynamic>?> _getPendingUserInvitationByToken(
    Connection connection,
    String token,
  ) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT id, email, token, role, invited_by, tenant_id, expires_at, accepted_at, accepted_by, created_at
        FROM user_invitations
        WHERE token = @token
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
        LIMIT 1
      '''),
      parameters: {'token': token},
    );

    if (result.isEmpty) return null;
    return result.first.toColumnMap();
  }

  Future<Map<String, dynamic>?> _getPendingUserInvitationByEmail(
    Connection connection, {
    required String email,
    required String tenantId,
  }) async {
    final result = await connection.execute(
      Sql.named('''
        SELECT id, email, token, role, invited_by, tenant_id, expires_at, accepted_at, accepted_by, created_at
        FROM user_invitations
        WHERE LOWER(email) = @email
          AND tenant_id = @tenantId
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
        LIMIT 1
      '''),
      parameters: {'email': email.toLowerCase(), 'tenantId': tenantId},
    );

    if (result.isEmpty) return null;
    return result.first.toColumnMap();
  }

  Future<UserModel> inviteUser({
    required String email,
    required String role,
    required String inviterUid,
    String? tenantId,
  }) async {
    final connection = await dbPool.getUserConnection();

    try {
      final normalizedEmail = email.trim().toLowerCase();
      final normalizedRole = _normalizeInviteRole(role);
      final inviter = await getUserByUid(inviterUid);
      if (inviter == null) {
        throw Exception('Unauthorized: Only owners or admins can invite users');
      }

      final inviterTenantId = tenantId?.trim().isNotEmpty == true
          ? tenantId!.trim()
          : _resolveTenantId(inviter);
      if (inviterTenantId == null || inviterTenantId.isEmpty) {
        throw Exception('Inviter has no tenant assigned');
      }

      final inviterUserId = await _getUserIdByUid(connection, inviterUid);
      if (inviterUserId == null) {
        throw Exception('Unauthorized: Only owners or admins can invite users');
      }

      final inviterRole = await _membershipRoleForUser(
        connection,
        userId: inviterUserId,
        tenantId: inviterTenantId,
        uid: inviterUid,
      );
      if (inviterRole == null || !['owner', 'admin'].contains(inviterRole)) {
        throw Exception('Unauthorized: Only owners or admins can invite users');
      }

      final existingActiveUser = await _getUserRowByEmail(
        connection,
        normalizedEmail,
      );
      if (existingActiveUser != null &&
          existingActiveUser['is_active'] == true) {
        final existingUserId = existingActiveUser['id'] as int?;
        if (existingUserId != null) {
          final existingMembership = await _getTenantMembershipRow(
            connection,
            userId: existingUserId,
            tenantId: inviterTenantId,
          );
          if (existingMembership != null) {
            throw Exception('User is already a member of this tenant');
          }
        }
      }

      final pendingInvite = await _getPendingUserInvitationByEmail(
        connection,
        email: normalizedEmail,
        tenantId: inviterTenantId,
      );

      if (pendingInvite != null) {
        throw Exception('An active invitation already exists for this email');
      }

      final invitationId = _generateInviteId();
      final inviteToken = _generateInviteToken();
      final expiresAt = DateTime.now().toUtc().add(const Duration(days: 7));

      await connection.execute(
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
          'invitedBy': inviterUid,
          'tenantId': inviterTenantId,
          'expiresAt': expiresAt,
        },
      );

      final tenant = await getTenantForUser(
        inviterUid,
        tenantId: inviterTenantId,
      );
      final inviteLink = _buildInviteLink(inviteToken);

      await _emailService.sendInviteEmail(
        recipientEmail: normalizedEmail,
        inviterName: inviter.displayName,
        organizationName: tenant?['name']?.toString() ?? 'Tenant',
        role: normalizedRole,
        inviteLink: inviteLink,
        expiresAt: expiresAt,
      );

      return _invitationToPendingUser({
        'id': invitationId,
        'email': normalizedEmail,
        'role': normalizedRole,
        'tenant_id': inviterTenantId,
        'created_at': DateTime.now().toUtc(),
      });
    } catch (e, st) {
      print('InviteUser Error: $e');
      print(st);
      rethrow;
    }
  }

  Future<UserModel?> validateInviteToken(String token) async {
    final connection = await dbPool.getUserConnection();
    final invitation = await _getPendingUserInvitationByToken(
      connection,
      token,
    );
    if (invitation == null) return null;
    return _invitationToPendingUser(invitation);
  }

  Future<Map<String, dynamic>> acceptInvite({
    required String inviteToken,
    required String authenticatedUid,
    required String displayName,
    String? phone,
  }) async {
    final connection = await dbPool.getUserConnection();

    try {
      final invitation = await _getPendingUserInvitationByToken(
        connection,
        inviteToken,
      );
      if (invitation == null) {
        throw Exception('Invalid or expired invite token');
      }

      final invitedEmail = invitation['email']?.toString();
      final invitedRole = invitation['role']?.toString() ?? 'viewer';
      final invitedBy = invitation['invited_by']?.toString();
      final tenantId = invitation['tenant_id']?.toString();

      if (invitedEmail == null || invitedEmail.isEmpty) {
        throw Exception('Invitation has no email');
      }
      if (tenantId == null || tenantId.isEmpty) {
        throw Exception('Invitation has no tenant scope');
      }

      final existingUser = await getUserByUid(authenticatedUid);
      if (existingUser != null &&
          existingUser.email?.trim().toLowerCase() !=
              invitedEmail.trim().toLowerCase()) {
        throw Exception(
          'This Google/Firebase account is already associated with a different user',
        );
      }

      final existingByEmail = await _getUserRowByEmail(
        connection,
        invitedEmail,
      );
      final hasTenantIdColumn = await _usersHasTenantIdColumn(connection);
      late final int userId;
      late final bool shouldSeedCanonicalTenant;

      if (existingByEmail == null) {
        await connection.execute(
          Sql.named(
            hasTenantIdColumn
                ? '''
                  INSERT INTO users (
                    uid,
                    email,
                    display_name,
                    role,
                    user_type,
                    is_active,
                    tenant_id,
                    organization_id,
                    phone,
                    invited_by,
                    created_at,
                    updated_at,
                    last_sign_in_at
                  ) VALUES (
                    @uid,
                    @email,
                    @displayName,
                    @role,
                    'user',
                    TRUE,
                    @tenantId,
                    @tenantId,
                    @phone,
                    @invitedBy,
                    NOW(),
                    NOW(),
                    NOW()
                  )
                '''
                : '''
                  INSERT INTO users (
                    uid,
                    email,
                    display_name,
                    role,
                    user_type,
                    is_active,
                    organization_id,
                    phone,
                    invited_by,
                    created_at,
                    updated_at,
                    last_sign_in_at
                  ) VALUES (
                    @uid,
                    @email,
                    @displayName,
                    @role,
                    'user',
                    TRUE,
                    @tenantId,
                    @phone,
                    @invitedBy,
                    NOW(),
                    NOW(),
                    NOW()
                  )
                ''',
          ),
          parameters: {
            'uid': authenticatedUid,
            'email': invitedEmail,
            'displayName': displayName,
            'role': invitedRole,
            'tenantId': tenantId,
            'phone': phone,
            'invitedBy': invitedBy,
          },
        );
        userId = (await _getUserIdByUid(connection, authenticatedUid))!;
        shouldSeedCanonicalTenant = true;
      } else {
        final currentUid = existingByEmail['uid']?.toString() ?? '';
        final isActive = existingByEmail['is_active'] == true;
        if (isActive &&
            currentUid.isNotEmpty &&
            currentUid != authenticatedUid) {
          throw Exception(
            'This email is already associated with a different active account',
          );
        }

        final currentTenantId =
            existingByEmail['tenant_id']?.toString() ??
            existingByEmail['organization_id']?.toString();
        shouldSeedCanonicalTenant =
            currentTenantId == null || currentTenantId.trim().isEmpty;

        await connection.execute(
          Sql.named(
            hasTenantIdColumn
                ? '''
                  UPDATE users SET
                    uid = @uid,
                    email = @email,
                    display_name = @displayName,
                    is_active = TRUE,
                    tenant_id = CASE
                      WHEN @seedCanonical THEN @tenantId
                      ELSE tenant_id
                    END,
                    organization_id = CASE
                      WHEN @seedCanonical THEN COALESCE(organization_id, @tenantId)
                      ELSE organization_id
                    END,
                    role = CASE
                      WHEN @seedCanonical THEN @role
                      ELSE role
                    END,
                    phone = @phone,
                    invited_by = @invitedBy,
                    last_sign_in_at = NOW(),
                    updated_at = NOW()
                  WHERE id = @id
                '''
                : '''
                  UPDATE users SET
                    uid = @uid,
                    email = @email,
                    display_name = @displayName,
                    is_active = TRUE,
                    organization_id = CASE
                      WHEN @seedCanonical THEN @tenantId
                      ELSE organization_id
                    END,
                    role = CASE
                      WHEN @seedCanonical THEN @role
                      ELSE role
                    END,
                    phone = @phone,
                    invited_by = @invitedBy,
                    last_sign_in_at = NOW(),
                    updated_at = NOW()
                  WHERE id = @id
                ''',
          ),
          parameters: {
            'id': existingByEmail['id'],
            'uid': authenticatedUid,
            'email': invitedEmail,
            'displayName': displayName,
            'role': invitedRole,
            'tenantId': tenantId,
            'phone': phone,
            'invitedBy': invitedBy,
            'seedCanonical': shouldSeedCanonicalTenant,
          },
        );
        userId = existingByEmail['id'] as int;
      }

      await _upsertTenantMembership(
        connection,
        userId: userId,
        tenantId: tenantId,
        role: invitedRole,
      );

      await connection.execute(
        Sql.named('''
          UPDATE user_invitations
          SET accepted_at = NOW(),
              accepted_by = @acceptedBy
          WHERE id = @id
            AND accepted_at IS NULL
        '''),
        parameters: {
          'id': invitation['id']?.toString(),
          'acceptedBy': authenticatedUid,
        },
      );

      try {
        final tenant = await getTenantForUser(
          authenticatedUid,
          tenantId: tenantId,
        );
        await _emailService.sendWelcomeEmail(
          recipientEmail: invitedEmail,
          userName: displayName,
          organizationName: tenant?['name']?.toString() ?? 'Tenant',
        );
      } catch (e) {
        print('Failed to send welcome email: $e');
      }

      final activatedUser = await getUserByUid(authenticatedUid);
      final tenant = await getTenantForUser(
        authenticatedUid,
        tenantId: tenantId,
      );
      final tenantMemberships = await getUserTenantMemberships(
        authenticatedUid,
      );

      try {
        final canonicalTenantId = _resolveTenantId(activatedUser);
        await _adminHelper.setCustomUserClaims(authenticatedUid, {
          'role': activatedUser?.role ?? invitedRole,
          'tenantId': canonicalTenantId,
          'organizationId': canonicalTenantId,
        });
      } catch (e) {
        print('Failed to set custom claims: $e');
      }

      return _jsonSafe({
        'user': activatedUser?.toJson(),
        'tenant': tenant,
        // Legacy key for backward compatibility.
        'organization': tenant,
        'active_tenant_id': tenantId,
        'tenants': tenantMemberships,
        'message': 'Account activated successfully',
      });
    } catch (e, st) {
      print('Accept invite error: $e');
      print(st);
      rethrow;
    }
  }

  Future<void> resendInvite(
    String email,
    String requesterUid, {
    String? requesterTenantId,
  }) async {
    final connection = await dbPool.getUserConnection();
    final normalizedEmail = email.trim().toLowerCase();

    final requester = await getUserByUid(requesterUid);
    if (requester == null) {
      throw Exception('Unauthorized');
    }

    final effectiveTenantId = requesterTenantId?.trim().isNotEmpty == true
        ? requesterTenantId!.trim()
        : _resolveTenantId(requester);
    if (effectiveTenantId == null || effectiveTenantId.isEmpty) {
      throw Exception('Requester has no tenant');
    }

    final requesterUserId = await _getUserIdByUid(connection, requesterUid);
    if (requesterUserId == null) {
      throw Exception('Unauthorized');
    }

    final requesterRole = await _membershipRoleForUser(
      connection,
      userId: requesterUserId,
      tenantId: effectiveTenantId,
      uid: requesterUid,
    );
    if (requesterRole == null || !['owner', 'admin'].contains(requesterRole)) {
      throw Exception('Unauthorized');
    }

    final pendingInvitation = await _getPendingUserInvitationByEmail(
      connection,
      email: normalizedEmail,
      tenantId: effectiveTenantId,
    );

    if (pendingInvitation == null) {
      throw Exception('No pending invite found for this email');
    }

    final newToken = _generateInviteToken();
    final newExpiresAt = DateTime.now().toUtc().add(const Duration(days: 7));

    await connection.execute(
      Sql.named('''
        UPDATE user_invitations SET
          token = @token,
          expires_at = @expiresAt
        WHERE id = @id
      '''),
      parameters: {
        'token': newToken,
        'expiresAt': newExpiresAt,
        'id': pendingInvitation['id']?.toString(),
      },
    );

    final tenant = await getTenantForUser(
      requesterUid,
      tenantId: effectiveTenantId,
    );
    final inviteLink = _buildInviteLink(newToken);

    await _emailService.sendInviteEmail(
      recipientEmail: normalizedEmail,
      inviterName: requester.displayName,
      organizationName: tenant?['name']?.toString() ?? 'Tenant',
      role: pendingInvitation['role']?.toString() ?? 'viewer',
      inviteLink: inviteLink,
      expiresAt: newExpiresAt,
    );
  }

  Future<void> revokeInvite(
    String email,
    String requesterUid, {
    String? requesterTenantId,
  }) async {
    final connection = await dbPool.getUserConnection();
    final normalizedEmail = email.trim().toLowerCase();

    final requester = await getUserByUid(requesterUid);
    if (requester == null) {
      throw Exception('Unauthorized');
    }

    final effectiveTenantId = requesterTenantId?.trim().isNotEmpty == true
        ? requesterTenantId!.trim()
        : _resolveTenantId(requester);
    if (effectiveTenantId == null || effectiveTenantId.isEmpty) {
      throw Exception('Requester has no tenant');
    }

    final requesterUserId = await _getUserIdByUid(connection, requesterUid);
    if (requesterUserId == null) {
      throw Exception('Unauthorized');
    }

    final requesterRole = await _membershipRoleForUser(
      connection,
      userId: requesterUserId,
      tenantId: effectiveTenantId,
      uid: requesterUid,
    );
    if (requesterRole == null || !['owner', 'admin'].contains(requesterRole)) {
      throw Exception('Unauthorized');
    }

    await connection.execute(
      Sql.named('''
        DELETE FROM user_invitations
        WHERE LOWER(email) = @email
          AND tenant_id = @tenantId
          AND accepted_at IS NULL
      '''),
      parameters: {'email': normalizedEmail, 'tenantId': effectiveTenantId},
    );

    final hasTenantIdColumn = await _usersHasTenantIdColumn(connection);
    await connection.execute(
      Sql.named(
        hasTenantIdColumn
            ? '''
              DELETE FROM users
              WHERE LOWER(email) = @email
                AND COALESCE(tenant_id, organization_id) = @tenantId
                AND is_active = FALSE
              '''
            : '''
              DELETE FROM users
              WHERE LOWER(email) = @email
                AND organization_id = @tenantId
                AND is_active = FALSE
              ''',
      ),
      parameters: {'email': normalizedEmail, 'tenantId': effectiveTenantId},
    );
  }

  Future<List<UserModel>> getPendingInvites(String tenantId) async {
    final connection = await dbPool.getUserConnection();

    final result = await connection.execute(
      Sql.named('''
        SELECT id, email, token, role, invited_by, tenant_id, expires_at, accepted_at, accepted_by, created_at
        FROM user_invitations
        WHERE tenant_id = @tenantId
          AND accepted_at IS NULL
          AND expires_at > NOW()
        ORDER BY created_at DESC
      '''),
      parameters: {'tenantId': tenantId},
    );

    return result
        .map((row) => _invitationToPendingUser(row.toColumnMap()))
        .toList();
  }

  Future<void> updateUserRole(
    String targetUid,
    String newRole,
    String requesterUid, {
    String? requesterTenantId,
  }) async {
    final connection = await dbPool.getUserConnection();
    final normalizedRole = normalizeManagedTeamRole(newRole);
    if (normalizedRole == null) {
      throw Exception(
        'Invalid role. Must be one of: owner, admin, editor, viewer',
      );
    }

    final requester = await getUserByUid(requesterUid);
    if (requester == null) {
      throw Exception('Unauthorized: Only owners or admins can update roles');
    }

    final targetUser = await getUserByUid(targetUid);
    if (targetUser == null) {
      throw Exception('Target user not found');
    }

    final effectiveTenantId = requesterTenantId?.trim().isNotEmpty == true
        ? requesterTenantId!.trim()
        : _resolveTenantId(requester);
    if (effectiveTenantId == null || effectiveTenantId.isEmpty) {
      throw Exception('Requester has no tenant');
    }

    final requesterUserId = await _getUserIdByUid(connection, requesterUid);
    final targetUserId = await _getUserIdByUid(connection, targetUid);
    if (requesterUserId == null || targetUserId == null) {
      throw Exception('Requester or target user is missing');
    }

    final requesterRole = await _membershipRoleForUser(
      connection,
      userId: requesterUserId,
      tenantId: effectiveTenantId,
      uid: requesterUid,
    );
    final targetRole = await _membershipRoleForUser(
      connection,
      userId: targetUserId,
      tenantId: effectiveTenantId,
      uid: targetUid,
    );
    final activeOwnerCount = targetRole == 'owner' && normalizedRole != 'owner'
        ? await _countActiveOwnersInTenant(connection, effectiveTenantId)
        : 0;

    assertTeamRoleChangeAllowed(
      requesterRole: requesterRole ?? '',
      requesterTenantId: effectiveTenantId,
      targetRole: targetRole ?? '',
      targetTenantId: targetRole == null ? null : effectiveTenantId,
      newRole: normalizedRole,
      targetIsActive: targetUser.isActive,
      activeOwnerCount: activeOwnerCount,
    );

    await _upsertTenantMembership(
      connection,
      userId: targetUserId,
      tenantId: effectiveTenantId,
      role: normalizedRole,
    );

    final canonicalTenantId = _resolveTenantId(targetUser);
    String claimsRole = targetUser.role;
    if (canonicalTenantId == null ||
        canonicalTenantId.isEmpty ||
        canonicalTenantId == effectiveTenantId) {
      claimsRole = normalizedRole;
      await connection.execute(
        Sql.named(
          'UPDATE users SET role=@role, updated_at=NOW() WHERE uid=@uid',
        ),
        parameters: {'role': normalizedRole, 'uid': targetUid},
      );
    }

    try {
      await _adminHelper.setCustomUserClaims(targetUid, {
        'role': claimsRole,
        'tenantId': canonicalTenantId,
        'organizationId': canonicalTenantId,
      });
    } catch (e) {
      throw Exception(
        'Role updated in DB but failed to update Firebase claims: $e',
      );
    }
  }

  Future<void> removeUserFromTenant({
    required String targetUid,
    required String requesterUid,
    String? requesterTenantId,
  }) async {
    final connection = await dbPool.getUserConnection();
    var revokeRefreshTokens = false;
    Map<String, dynamic>? claimsToApply;

    await _runInTransaction(connection, () async {
      final requester = await _getUserByUidOnConnection(
        connection,
        requesterUid,
      );
      if (requester == null) {
        throw Exception('Unauthorized: Only owners or admins can remove users');
      }

      final effectiveTenantId = requesterTenantId?.trim().isNotEmpty == true
          ? requesterTenantId!.trim()
          : _resolveTenantId(requester);
      if (effectiveTenantId == null || effectiveTenantId.isEmpty) {
        throw Exception('Requester has no tenant');
      }

      final targetUser = await _getUserByUidOnConnection(connection, targetUid);
      if (targetUser == null) {
        throw Exception('Target user not found');
      }

      if (targetUid == requesterUid) {
        throw Exception(
          'You cannot remove your own account from the organization via this endpoint',
        );
      }

      final requesterUserId = await _getUserIdByUid(connection, requesterUid);
      final targetUserId = await _getUserIdByUid(connection, targetUid);
      if (requesterUserId == null || targetUserId == null) {
        throw Exception('Requester or target user is missing');
      }

      final requesterRole = await _membershipRoleForUser(
        connection,
        userId: requesterUserId,
        tenantId: effectiveTenantId,
        uid: requesterUid,
      );
      if (requesterRole == null ||
          !['owner', 'admin'].contains(requesterRole)) {
        throw Exception('Unauthorized: Only owners or admins can remove users');
      }

      final targetRole = await _membershipRoleForUser(
        connection,
        userId: targetUserId,
        tenantId: effectiveTenantId,
        uid: targetUid,
      );
      if (targetRole == null) {
        throw Exception('Target user not found in requester tenant');
      }

      if (!targetUser.isActive) {
        throw Exception('Target user is already inactive');
      }

      if (targetRole == 'owner' && requesterRole != 'owner') {
        throw Exception('Unauthorized: Only owners can remove an owner');
      }

      final hasTenantIdColumn = await _usersHasTenantIdColumn(connection);

      if (targetRole == 'owner') {
        final ownerCount = await _countActiveOwnersInTenant(
          connection,
          effectiveTenantId,
        );
        if (ownerCount <= 1) {
          throw Exception('Cannot remove the only owner in the organization');
        }
      }

      await _deleteTenantMembership(
        connection,
        userId: targetUserId,
        tenantId: effectiveTenantId,
      );

      final remainingMembershipCount = await _countMembershipsForUser(
        connection,
        targetUserId,
      );
      final currentCanonicalTenantId = _resolveTenantId(targetUser);

      if (remainingMembershipCount <= 0) {
        await connection.execute(
          Sql.named(
            hasTenantIdColumn
                ? '''
                  UPDATE users
                  SET is_active = FALSE,
                      tenant_id = COALESCE(tenant_id, organization_id, @tenantId),
                      organization_id = COALESCE(organization_id, tenant_id, @tenantId),
                      parent_user_id = NULL,
                      updated_at = NOW()
                  WHERE uid = @uid
                '''
                : '''
                  UPDATE users
                  SET is_active = FALSE,
                      organization_id = COALESCE(organization_id, @tenantId),
                      parent_user_id = NULL,
                      updated_at = NOW()
                  WHERE uid = @uid
                ''',
          ),
          parameters: {'uid': targetUid, 'tenantId': effectiveTenantId},
        );

        claimsToApply = {'role': 'removed'};
        revokeRefreshTokens = true;
        return;
      }

      if (currentCanonicalTenantId == null ||
          currentCanonicalTenantId.isEmpty ||
          currentCanonicalTenantId == effectiveTenantId) {
        final nextCanonicalTenantId = await _firstTenantMembershipForUser(
          connection,
          targetUserId,
        );
        if (nextCanonicalTenantId == null || nextCanonicalTenantId.isEmpty) {
          throw Exception(
            'User still has memberships but no canonical tenant could be determined',
          );
        }

        final nextCanonicalRole = await _membershipRoleForUser(
          connection,
          userId: targetUserId,
          tenantId: nextCanonicalTenantId,
          uid: targetUid,
        );

        await connection.execute(
          Sql.named(
            hasTenantIdColumn
                ? '''
                  UPDATE users
                  SET role = @role,
                      tenant_id = @tenantId,
                      organization_id = @tenantId,
                      updated_at = NOW()
                  WHERE uid = @uid
                '''
                : '''
                  UPDATE users
                  SET role = @role,
                      organization_id = @tenantId,
                      updated_at = NOW()
                  WHERE uid = @uid
                ''',
          ),
          parameters: {
            'role': nextCanonicalRole ?? targetUser.role,
            'tenantId': nextCanonicalTenantId,
            'uid': targetUid,
          },
        );

        claimsToApply = {
          'role': nextCanonicalRole ?? targetUser.role,
          'tenantId': nextCanonicalTenantId,
          'organizationId': nextCanonicalTenantId,
        };
      }
    });

    if (claimsToApply != null) {
      try {
        await _adminHelper.setCustomUserClaims(targetUid, claimsToApply!);
      } catch (e) {
        print('Failed to update custom claims for user $targetUid: $e');
      }
    }

    if (revokeRefreshTokens) {
      try {
        await _adminHelper.revokeRefreshTokens(targetUid);
      } catch (e) {
        print(
          'Failed to revoke refresh tokens for removed user $targetUid: $e',
        );
      }
    }
  }

  List<Map<String, String>> getAvailableRoles() {
    return [
      {'id': 'owner', 'name': 'Owner', 'description': 'Full access + billing.'},
      {
        'id': 'admin',
        'name': 'Admin',
        'description': 'Full access except billing.',
      },
      {
        'id': 'editor',
        'name': 'Editor',
        'description': 'Can create and edit data.',
      },
      {'id': 'viewer', 'name': 'Viewer', 'description': 'Read-only access.'},
    ];
  }

  Future<List<UserModel>> getTeamMembersByTenant(String tenantId) async {
    final connection = await dbPool.getUserConnection();

    final result = await connection.execute(
      Sql.named('''
        SELECT
          u.*,
          tu.role AS membership_role
        FROM tenant_users tu
        JOIN users u ON u.id = tu.user_id
        WHERE tu.tenant_id = @tenantId
        ORDER BY tu.joined_at ASC, u.created_at ASC
      '''),
      parameters: {'tenantId': tenantId},
    );

    final members = result.map((row) {
      final map = row.toColumnMap();
      map['role'] = map['membership_role']?.toString() ?? map['role'];
      return UserModel.fromJson(map);
    }).toList();

    // Cross-reference with tenant owner_id to guarantee the org creator
    // always has the 'owner' role, even if the DB value drifted.
    final ownerUid = await _getTenantOwnerUid(tenantId);
    if (ownerUid != null) {
      for (var i = 0; i < members.length; i++) {
        if (members[i].uid == ownerUid && members[i].role != 'owner') {
          members[i] = members[i].copyWith(role: 'owner');
        }
      }
    }

    return members;
  }

  /// Looks up the canonical owner UID for [tenantId] from the application_data
  /// database. Returns `null` when the tenant row is missing.
  Future<String?> _getTenantOwnerUid(String tenantId) async {
    try {
      final rows = await dbPool.queryApp(
        'SELECT owner_id FROM tenants WHERE id = @id LIMIT 1',
        substitutionValues: {'id': tenantId},
      );
      if (rows.isEmpty) return null;
      return rows.first['owner_id']?.toString();
    } catch (_) {
      return null;
    }
  }

  // Backward-compatible alias.
  Future<List<UserModel>> getTeamMembersByOrganization(String organizationId) {
    return getTeamMembersByTenant(organizationId);
  }

  /// Recursively walks [value] and converts any [DateTime] instances to
  /// ISO-8601 strings so the result is always safe for [jsonEncode].
  static dynamic _jsonSafe(dynamic value) {
    if (value is DateTime) return value.toIso8601String();
    if (value is Map) {
      return value.map((k, v) => MapEntry(k, _jsonSafe(v)));
    }
    if (value is List) {
      return value.map(_jsonSafe).toList();
    }
    return value;
  }
}
