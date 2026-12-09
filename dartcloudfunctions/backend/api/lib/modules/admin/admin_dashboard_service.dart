import 'dart:convert';
import 'dart:typed_data';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_core/entities/admin_user.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/user.dart';
import 'package:postgres/postgres.dart';

class DashboardService {
  final PostgresPool db;
  final AvatarService _avatarService;
  DashboardService(this.db, this._avatarService);

  // ========================================================================
  // 1. FUNCTIONS LOGIC (Uses queryApp)
  // ========================================================================

  Future<Map<String, dynamic>> listFunctions({
    required int page,
    required int limit,
    String? status,
    String? search,
    String? tenantId,
    String sortBy = 'created_at',
    String sortOrder = 'desc',
  }) async {
    final offset = (page - 1) * limit;

    // Build Query
    final conditions = <String>[];
    final values = <String, dynamic>{};

    if (status != null && status.isNotEmpty) {
      conditions.add('status = @status');
      values['status'] = status;
    }
    if (tenantId != null && tenantId.isNotEmpty) {
      conditions.add('tenant_id = @tenantId');
      values['tenantId'] = tenantId;
    }
    if (search != null && search.isNotEmpty) {
      conditions.add('(name ILIKE @search OR description ILIKE @search)');
      values['search'] = '%$search%';
    }

    final whereClause = conditions.isEmpty
        ? ''
        : 'WHERE ${conditions.join(' AND ')}';

    final validSortColumns = ['name', 'created_at', 'updated_at', 'status'];
    final sortColumn = validSortColumns.contains(sortBy)
        ? sortBy
        : 'created_at';
    final sortDir = sortOrder.toLowerCase() == 'asc' ? 'ASC' : 'DESC';

    final countResult = await db.queryApp(
      'SELECT COUNT(*) as count FROM functions $whereClause',
      substitutionValues: values,
    );
    final totalCount = countResult.first['count'] as int;

    final query =
        '''
      SELECT * FROM functions 
      $whereClause
      ORDER BY $sortColumn $sortDir
      LIMIT @limit OFFSET @offset
    ''';

    values['limit'] = limit;
    values['offset'] = offset;

    final result = await db.queryApp(query, substitutionValues: values);

    final functions = result
        .map((row) => FunctionModel.fromJson(row).toJson())
        .toList();

    return {'data': functions, 'totalCount': totalCount};
  }

  Future<Map<String, dynamic>?> getFunctionById(String id) async {
    final result = await db.queryApp(
      'SELECT * FROM functions WHERE id = @id',
      substitutionValues: {'id': id},
    );

    if (result.isEmpty) return null;
    return FunctionModel.fromJson(result.first).toJson();
  }

  // ========================================================================
  // 2. USERS LOGIC (Uses queryUser)
  // ========================================================================

  Future<Map<String, dynamic>> listUsers({
    required int page,
    required int limit,
    String? userType,
    String? role,
    bool? isActive,
    String? search,
    String? organizationId,
    String sortBy = 'created_at',
    String sortOrder = 'desc',
  }) async {
    final offset = (page - 1) * limit;

    final conditions = <String>[];
    final values = <String, dynamic>{};

    if (userType != null && userType.isNotEmpty) {
      conditions.add('user_type = @userType');
      values['userType'] = userType;
    }
    if (role != null && role.isNotEmpty) {
      conditions.add('role = @role');
      values['role'] = role;
    }
    if (isActive != null) {
      conditions.add('is_active = @isActive');
      values['isActive'] = isActive;
    }
    if (organizationId != null && organizationId.isNotEmpty) {
      conditions.add('COALESCE(tenant_id, organization_id) = @organizationId');
      values['organizationId'] = organizationId;
    }
    if (search != null && search.isNotEmpty) {
      conditions.add('(email ILIKE @search OR display_name ILIKE @search)');
      values['search'] = '%$search%';
    }

    final whereClause = conditions.isEmpty
        ? ''
        : 'WHERE ${conditions.join(' AND ')}';

    final validSortColumns = [
      'email',
      'display_name',
      'created_at',
      'last_sign_in_at',
      'role',
      'user_type',
    ];
    final sortColumn = validSortColumns.contains(sortBy)
        ? sortBy
        : 'created_at';
    final sortDir = sortOrder.toLowerCase() == 'asc' ? 'ASC' : 'DESC';

    final countResult = await db.queryUser(
      'SELECT COUNT(*) as count FROM users $whereClause',
      substitutionValues: values,
    );
    final totalCount = countResult.first['count'] as int;

    final query =
        '''
      SELECT * FROM users 
      $whereClause
      ORDER BY $sortColumn $sortDir
      LIMIT @limit OFFSET @offset
    ''';

    final dataQueryValues = Map<String, dynamic>.from(values);
    dataQueryValues['limit'] = limit;
    dataQueryValues['offset'] = offset;

    final result = await db.queryUser(
      query,
      substitutionValues: dataQueryValues,
    );

    final users = result
        .map((row) => UserModel.fromJson(row).toJson())
        .toList();

    final stats = await _getUserStatistics(whereClause, values);

    return {'data': users, 'totalCount': totalCount, 'statistics': stats};
  }

  Future<Map<String, dynamic>?> getUserById(String id) async {
    final result = await db.queryUser(
      '''
        SELECT *
        FROM users
        WHERE uid = @id OR id::text = @id
        LIMIT 1
      ''',
      substitutionValues: {'id': id},
    );

    if (result.isEmpty) return null;
    return UserModel.fromJson(result.first).toJson();
  }

  /// 🔹 Get a user by their UID

  Future<Map<String, dynamic>?> updateUserStatus(
    String userId,
    bool isActive,
  ) async {
    final result = await db.queryUser(
      '''
    UPDATE users
    SET is_active = @isActive,
        updated_at = NOW()
    WHERE uid = @userId OR id::text = @userId
    RETURNING *
    ''',
      substitutionValues: {'isActive': isActive, 'userId': userId},
    );

    if (result.isEmpty) return null;

    return UserModel.fromJson(result.first).toJson();
  }

  Future<Map<String, dynamic>?> updateUserRole(
    String userId,
    String role,
  ) async {
    final normalizedRole = role.trim().toLowerCase();
    const validRoles = {'owner', 'admin', 'editor', 'viewer'};
    if (!validRoles.contains(normalizedRole)) {
      throw ArgumentError(
        'Invalid role. Must be one of: owner, admin, editor, viewer',
      );
    }

    final result = await db.queryUser(
      '''
      UPDATE users
      SET role = @role,
          updated_at = NOW()
      WHERE uid = @userId OR id::text = @userId
      RETURNING *
      ''',
      substitutionValues: {'role': normalizedRole, 'userId': userId},
    );

    if (result.isEmpty) return null;

    final updatedUser = UserModel.fromJson(result.first);
    final tenantId = updatedUser.tenantId ?? updatedUser.organizationId;

    if (tenantId != null && tenantId.trim().isNotEmpty) {
      await db.queryUser(
        '''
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
        ''',
        substitutionValues: {
          'tenantId': tenantId,
          'userId': updatedUser.id,
          'role': normalizedRole,
        },
      );
    }

    return updatedUser.copyWith(role: normalizedRole).toJson();
  }
  // ========================================================================
  // SYSTEM ADMIN ROLE MANAGEMENT
  // ========================================================================

  /// Get the role of a specific System Admin
  Future<String?> getSystemAdminRole(String userId) async {
    final result = await db.queryApp(
      'SELECT role FROM admin_users WHERE user_id = @id',
      substitutionValues: {'id': userId},
    );

    if (result.isEmpty) return null;
    return result.first['role'] as String?;
  }

  /// Update the role of a System Admin (SuperUser or AortemSupport)
  Future<AdminUser?> updateSystemAdminRole(
    String userId,
    String newRole,
  ) async {
    // 1. Validate allowed System Admin roles
    const validSysRoles = ['SuperUser', 'AortemSupport'];

    if (!validSysRoles.contains(newRole)) {
      throw ArgumentError(
        'Invalid System Role. Must be one of: ${validSysRoles.join(', ')}',
      );
    }

    // 2. Update database
    final connection = await db.getAppConnection();
    final result = await connection.execute(
      Sql.named('''
        UPDATE admin_users 
        SET role = @role, updated_at = NOW() 
        WHERE user_id = @id 
        RETURNING *
      '''),
      parameters: {'role': newRole, 'id': userId},
    );

    if (result.isEmpty) return null;

    // 3. Return updated object
    // Assuming AdminUser.fromMap maps the DB columns correctly
    return AdminUser.fromMap(result.first.toColumnMap());
  }
  // ========================================================================
  // 3. ADMIN SETTINGS & STATS LOGIC
  // ========================================================================

  /// Fetches the Admin User's profile for the settings page
  Future<Map<String, dynamic>?> getAdminSettings(String userId) async {
    final result = await db.queryApp(
      'SELECT * FROM admin_users WHERE user_id = @id',
      substitutionValues: {'id': userId},
    );

    if (result.isEmpty) return null;

    return AdminUser.fromMap(result.first).toJson();
  }

  // ========================================================================
  // ADMIN AVATAR LOGIC (Matches User Logic)
  // ========================================================================
  Future<String> uploadAvatar({
    required String tenantId,
    required String userId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    // Delete old avatar if exists
    final connection = await db.getAppConnection();
    final result = await connection.execute(
      Sql.named('SELECT photo_url FROM admin_users WHERE user_id=@id'),
      parameters: {'id': userId},
    );

    if (result.isNotEmpty) {
      final oldObjectPath = result.first[0] as String?;
      if (oldObjectPath != null && oldObjectPath.isNotEmpty) {
        try {
          await _avatarService.deleteObject(oldObjectPath);
        } catch (e) {
          print('Warning: Failed to delete old avatar: $e');
        }
      }
    }

    // Upload to GCS
    final uploadResult = await _avatarService.uploadAvatar(
      tenantId: tenantId,
      userId: userId,
      bytes: bytes,
      contentType: contentType,
    );

    final objectPath = uploadResult['objectPath'] as String;

    // Update Admin DB
    await connection.execute(
      Sql.named('UPDATE admin_users SET photo_url=@photoUrl WHERE user_id=@id'),
      parameters: {'photoUrl': objectPath, 'id': userId},
    );

    return objectPath;
  }

  /// Get avatar bytes
  Future<Map<String, dynamic>?> getAvatarBytes(String userId) async {
    final connection = await db.getAppConnection();

    final result = await connection.execute(
      Sql.named('SELECT photo_url FROM admin_users WHERE user_id=@id'),
      parameters: {'id': userId},
    );

    if (result.isEmpty) return null;

    final objectPath = result.first[0] as String?;
    if (objectPath == null || objectPath.isEmpty) return null;

    final exists = await _avatarService.objectExists(objectPath);
    if (!exists) return null;

    return await _avatarService.getAvatarBytes(objectPath);
  }

  /// Delete avatar and update DB
  Future<void> deleteAvatar(String userId) async {
    final connection = await db.getAppConnection();

    final result = await connection.execute(
      Sql.named('SELECT photo_url FROM admin_users WHERE user_id=@id'),
      parameters: {'id': userId},
    );

    if (result.isNotEmpty) {
      final objectPath = result.first[0] as String?;
      if (objectPath != null && objectPath.isNotEmpty) {
        try {
          await _avatarService.deleteObject(objectPath);
        } catch (e) {
          print('Warning: Failed to delete avatar from storage: $e');
        }
      }
    }

    // Set DB field to NULL
    await connection.execute(
      Sql.named('UPDATE admin_users SET photo_url=NULL WHERE user_id=@id'),
      parameters: {'id': userId},
    );
  }
  // ADMIN SETTINGS UPDATE LOGIC
  // ========================================================================

  /// Update admin general settings (displayName, phone, language)
  Future<AdminUser?> updateGeneralSettings(
    String userId,
    Map<String, dynamic> data,
  ) async {
    final connection = await db.getAppConnection();

    final updates = <String>[];
    final params = <String, dynamic>{'id': userId};

    if (data.containsKey('displayName')) {
      updates.add('display_name=@displayName');
      params['displayName'] = data['displayName'];
    }

    if (data.containsKey('phone')) {
      updates.add('phone=@phone');
      params['phone'] = data['phone'];
    }

    if (data.containsKey('language')) {
      updates.add('language=@language');
      params['language'] = data['language'];
    }

    if (updates.isEmpty) return getAdminById(userId);

    updates.add('updated_at=NOW()');

    final query =
        'UPDATE admin_users SET ${updates.join(', ')} WHERE user_id=@id';
    await connection.execute(Sql.named(query), parameters: params);

    return getAdminById(userId);
  }

  /// Get admin by user ID (public helper)
  Future<AdminUser?> getAdminById(String userId) async {
    final result = await db.queryApp(
      'SELECT * FROM admin_users WHERE user_id = @id',
      substitutionValues: {'id': userId},
    );
    if (result.isEmpty) return null;
    return AdminUser.fromMap(result.first);
  }

  Future<bool> updatePreferences(
    String userId,
    Map<String, dynamic> preferences,
  ) async {
    final result = await db.queryUser(
      '''
        UPDATE users
        SET preferences = @preferences, updated_at = NOW()
        WHERE id = @id OR uid = @uid
        RETURNING *
      ''',
      substitutionValues: {
        'preferences': jsonEncode(preferences),
        'id': userId,
        'uid': userId,
      },
    );
    return result.isNotEmpty;
  }

  Future<Map<String, dynamic>> getDashboardStats() async {
    // Query User DB (App End Users)
    final userStats = await db.queryUser('''
        SELECT 
          COUNT(*) as total_users,
          COUNT(*) FILTER (WHERE is_active = true) as active_users
        FROM users
      ''');

    // Query Admin DB (System Admins from admin_users table)
    final adminStats = await db.queryApp('''
       SELECT COUNT(*) as total_admins FROM admin_users
    ''');

    // Query Function DB
    final functionStats = await db.queryApp('''
        SELECT 
          COUNT(*) as total_functions,
          COUNT(*) FILTER (WHERE status = 'healthy') as healthy_functions,
          COUNT(*) FILTER (WHERE status = 'unhealthy') as unhealthy_functions,
          COUNT(*) FILTER (WHERE status = 'draft') as draft_functions
        FROM functions
      ''');

    // Query Recent Activity (From App Users)
    final recentActivity = await db.queryUser('''
        SELECT 'user' as type, display_name as name, created_at as timestamp
        FROM users ORDER BY created_at DESC LIMIT 5
      ''');

    final userRow = userStats.first;
    final adminRow = adminStats.first;
    final functionRow = functionStats.first;

    return {
      'users': {
        'total': userRow['total_users'],
        'active': userRow['active_users'],
        'admins': adminRow['total_admins'], // Count from admin_users table
      },
      'functions': {
        'total': functionRow['total_functions'],
        'healthy': functionRow['healthy_functions'],
        'unhealthy': functionRow['unhealthy_functions'],
        'draft': functionRow['draft_functions'],
      },
      'recentActivity': recentActivity
          .map(
            (row) => {
              'type': row['type'],
              'name': row['name'],
              'timestamp': (row['timestamp'] as DateTime).toIso8601String(),
            },
          )
          .toList(),
    };
  }

  // ========================================================================
  // HELPERS
  // ========================================================================

  Future<Map<String, dynamic>> _getUserStatistics(
    String whereClause,
    Map<String, dynamic> values,
  ) async {
    final query =
        '''
      SELECT 
        COUNT(*) FILTER (WHERE is_active = true) as active_count,
        COUNT(*) FILTER (WHERE is_active = false) as inactive_count,
        COUNT(DISTINCT user_type) as user_types_count,
        COUNT(DISTINCT role) as roles_count
      FROM users
      $whereClause
    ''';

    final result = await db.queryUser(query, substitutionValues: values);
    final row = result.first;

    return {
      'activeUsers': row['active_count'],
      'inactiveUsers': row['inactive_count'],
      'userTypes': row['user_types_count'],
      'roles': row['roles_count'],
    };
  }
}
