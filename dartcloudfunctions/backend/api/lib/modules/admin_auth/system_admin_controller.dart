/// System Admin Controller - Complete Version
/// Handles system-wide operations (tenants, users, metrics)
/// Only accessible by super_user role

import 'dart:async';
import 'dart:convert';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:ds_shelf/ds_shelf.dart';
import 'package:postgres/postgres.dart';

class SystemAdminController {
  final Connection _db; // Application database (tenants, flags, projects)
  final Connection _userDb; // User database (users, organizations)
  final LOGGING.Logger _logger = LOGGING.Logger('SystemAdminController');

  SystemAdminController(this._db, this._userDb);

  // Public getters for routes
  Handler get listAllTenants => _listAllTenants;
  Handler get getTenantDetails => _getTenantDetails;
  Handler get updateTenantSubscription => _updateTenantSubscription;
  Handler get updateTenantStatus => _updateTenantStatus;
  Handler get getSystemMetrics => _getSystemMetrics;
  Handler get listSystemUsers => _listSystemUsers;
  Handler get getUserDetails => _getUserDetails;
  Handler get updateUserStatus => _updateUserStatus;
  Handler get cleanupExpiredData => _cleanupExpiredData;
  Handler get getRecentActivity => _getRecentActivity;
  Handler get searchTenants => _searchTenants;
  Handler get searchUsers => _searchUsers;

  // ========================================================================
  // TENANT MANAGEMENT
  // ========================================================================

  /// List all tenants with pagination and filtering
  Future<Response> _listAllTenants(Request request) async {
    try {
      _checkSuperUser(request);

      final params = request.url.queryParameters;
      final page = int.tryParse(params['page'] ?? '1') ?? 1;
      final pageSize = int.tryParse(params['pageSize'] ?? '20') ?? 20;
      final status = params['status']; // 'active', 'inactive', 'sandbox'
      final plan =
          params['plan']; // 'sandbox', 'standard', 'enhanced', 'enterprise'

      final conditions = <String>[];
      final values = <String, dynamic>{};

      if (status == 'active') {
        conditions.add('t.is_active = true');
      } else if (status == 'inactive') {
        conditions.add('t.is_active = false');
      } else if (status == 'sandbox') {
        conditions.add('t.is_sandbox = true');
      }

      if (plan != null && plan.isNotEmpty) {
        conditions.add("t.subscription->>'plan' = @plan");
        values['plan'] = plan;
      }

      final whereClause = conditions.isEmpty
          ? ''
          : 'WHERE ${conditions.join(' AND ')}';

      final result = await _db.execute(
        Sql.named('''
          SELECT t.id, t.name, t.primary_email, t.contact_name, t.owner_id, 
                 t.is_active, t.is_sandbox, t.created_at, t.updated_at,
                 t.subscription->>'plan' as plan,
                 t.subscription->>'status' as status,
                 COUNT(f.id) as flag_count
          FROM tenants t
          LEFT JOIN flags f ON t.id = f.tenant_id
          $whereClause
          GROUP BY t.id, t.name, t.primary_email, t.contact_name, t.owner_id,
                   t.is_active, t.is_sandbox, t.created_at, t.updated_at,
                   t.subscription->>'plan', t.subscription->>'status'
          ORDER BY t.created_at DESC
          LIMIT @pageSize OFFSET @offset
        '''),
        parameters: {
          ...values,
          'pageSize': pageSize,
          'offset': (page - 1) * pageSize,
        },
      );

      final tenants = result.map((row) {
        final map = row.toColumnMap();
        return {
          'id': map['id'],
          'name': map['name'],
          'primaryEmail': map['primary_email'],
          'contactName': map['contact_name'],
          'ownerId': map['owner_id'],
          'isActive': map['is_active'],
          'isSandbox': map['is_sandbox'],
          'createdAt': (map['created_at'] as DateTime).toIso8601String(),
          'updatedAt': (map['updated_at'] as DateTime).toIso8601String(),
          'plan': map['plan'],
          'status': map['status'],
          'flagCount': map['flag_count'],
        };
      }).toList();

      // Get total count
      final countResult = await _db.execute(
        Sql.named('SELECT COUNT(*) FROM tenants t $whereClause'),
        parameters: values,
      );
      final total = countResult.first[0] as int;

      return _jsonResponse({
        'success': true,
        'tenants': tenants,
        'pagination': {
          'page': page,
          'pageSize': pageSize,
          'total': total,
          'pages': (total / pageSize).ceil(),
        },
      });
    } catch (e) {
      _logger.severe('Error listing tenants: $e');
      return _handleError(e);
    }
  }

  /// Get detailed information about a specific tenant
  Future<Response> _getTenantDetails(Request request) async {
    try {
      _checkSuperUser(request);

      final tenantId = request.params['tenantId'];
      if (tenantId == null) {
        return _errorResponse('Tenant ID is required', 400);
      }

      // Query main db for tenant + flags + projects
      final tenantResult = await _db.execute(
        Sql.named('''
          SELECT t.id, t.name, t.primary_email, t.contact_name, t.owner_id,
                 t.is_active, t.is_sandbox, t.environments, t.api_key,
                 t.subscription, t.sandbox_account, t.created_at, t.updated_at,
                 COUNT(DISTINCT f.id) as flag_count,
                 COUNT(DISTINCT p.id) as project_count
          FROM tenants t
          LEFT JOIN flags f ON t.id = f.tenant_id
          LEFT JOIN projects p ON t.id = p.tenant_id
          WHERE t.id = @tenantId
          GROUP BY t.id
        '''),
        parameters: {'tenantId': tenantId},
      );

      if (tenantResult.isEmpty) {
        return _errorResponse('Tenant not found', 404);
      }

      // Query userDb for user count
      final userCountResult = await _userDb.execute(
        Sql.named(
          'SELECT COUNT(*) FROM tenant_users WHERE tenant_id = @tenantId',
        ),
        parameters: {'tenantId': tenantId},
      );

      final userCount = userCountResult.first[0] as int;
      final tenant = tenantResult.first.toColumnMap();

      final tenantDetails = {
        'id': tenant['id'],
        'name': tenant['name'],
        'primaryEmail': tenant['primary_email'],
        'contactName': tenant['contact_name'],
        'ownerId': tenant['owner_id'],
        'isActive': tenant['is_active'],
        'isSandbox': tenant['is_sandbox'],
        'environments': tenant['environments'],
        'apiKey': tenant['api_key'],
        'subscription': tenant['subscription'],
        'sandboxAccount': tenant['sandbox_account'],
        'createdAt': tenant['created_at'] != null
            ? (tenant['created_at'] as DateTime).toIso8601String()
            : null,
        'updatedAt': tenant['updated_at'] != null
            ? (tenant['updated_at'] as DateTime).toIso8601String()
            : null,
        'metrics': {
          'flagCount': tenant['flag_count'],
          'projectCount': tenant['project_count'],
          'userCount': userCount,
        },
      };

      return _jsonResponse({'success': true, 'tenant': tenantDetails});
    } catch (e) {
      _logger.severe('Error getting tenant details: $e');
      return _handleError(e);
    }
  }

  /// Update tenant subscription
  Future<Response> _updateTenantSubscription(Request request) async {
    try {
      _checkSuperUser(request);

      final tenantId = request.params['tenantId'];
      if (tenantId == null) {
        return _errorResponse('Tenant ID is required', 400);
      }

      final body = jsonDecode(await request.readAsString());

      Map<String, dynamic>? subscription;
      if (body.containsKey('subscription')) {
        subscription = body['subscription'] as Map<String, dynamic>?;
      } else if (body.containsKey('plan')) {
        subscription = {
          'plan': body['plan'],
          if (body.containsKey('status')) 'status': body['status'],
        };
      }

      if (subscription == null || subscription.isEmpty) {
        return _errorResponse('Subscription data is required', 400);
      }

      // Get existing subscription
      final existingResult = await _db.execute(
        Sql.named('SELECT subscription FROM tenants WHERE id = @tenantId'),
        parameters: {'tenantId': tenantId},
      );

      if (existingResult.isEmpty) {
        return _errorResponse('Tenant not found', 404);
      }

      final existingSubscription =
          existingResult.first[0] as Map<String, dynamic>? ?? {};
      final mergedSubscription = {...existingSubscription, ...subscription};

      await _db.execute(
        Sql.named('''
          UPDATE tenants 
          SET subscription = @subscription::jsonb, updated_at = NOW()
          WHERE id = @tenantId
        '''),
        parameters: {
          'tenantId': tenantId,
          'subscription': jsonEncode(mergedSubscription),
        },
      );

      return _jsonResponse({
        'success': true,
        'message': 'Subscription updated successfully',
        'subscription': mergedSubscription,
      });
    } catch (e) {
      _logger.severe('Error updating subscription: $e');
      return _handleError(e);
    }
  }

  /// Update tenant status (activate/deactivate)
  Future<Response> _updateTenantStatus(Request request) async {
    try {
      _checkSuperUser(request);

      final tenantId = request.params['tenantId'];
      if (tenantId == null) {
        return _errorResponse('Tenant ID is required', 400);
      }

      final body = jsonDecode(await request.readAsString());
      final isActive = body['isActive'] as bool?;

      if (isActive == null) {
        return _errorResponse('isActive is required', 400);
      }

      await _db.execute(
        Sql.named('''
          UPDATE tenants 
          SET is_active = @isActive, updated_at = NOW()
          WHERE id = @tenantId
        '''),
        parameters: {'tenantId': tenantId, 'isActive': isActive},
      );

      return _jsonResponse({
        'success': true,
        'message': 'Tenant status updated successfully',
        'isActive': isActive,
      });
    } catch (e) {
      _logger.severe('Error updating tenant status: $e');
      return _handleError(e);
    }
  }

  /// Search tenants
  Future<Response> _searchTenants(Request request) async {
    try {
      _checkSuperUser(request);

      final query = request.url.queryParameters['q'] ?? '';
      if (query.isEmpty) {
        return _errorResponse('Search query is required', 400);
      }

      final result = await _db.execute(
        Sql.named('''
          SELECT id, name, primary_email, contact_name, 
                 is_active, subscription->>'plan' as plan
          FROM tenants
          WHERE name ILIKE @query 
             OR primary_email ILIKE @query
             OR contact_name ILIKE @query
          ORDER BY created_at DESC
          LIMIT 20
        '''),
        parameters: {'query': '%$query%'},
      );

      final tenants = result.map((row) {
        final map = row.toColumnMap();
        return {
          'id': map['id'],
          'name': map['name'],
          'primaryEmail': map['primary_email'],
          'contactName': map['contact_name'],
          'isActive': map['is_active'],
          'plan': map['plan'],
        };
      }).toList();

      return _jsonResponse({
        'success': true,
        'tenants': tenants,
        'total': tenants.length,
      });
    } catch (e) {
      _logger.severe('Error searching tenants: $e');
      return _handleError(e);
    }
  }

  // ========================================================================
  // USER MANAGEMENT
  // ========================================================================

  /// List all system users
  Future<Response> _listSystemUsers(Request request) async {
    try {
      _checkSuperUser(request);

      final params = request.url.queryParameters;
      final page = int.tryParse(params['page'] ?? '1') ?? 1;
      final pageSize = int.tryParse(params['pageSize'] ?? '20') ?? 20;

      final result = await _userDb.execute(
        Sql.named('''
          SELECT u.id, u.uid, u.email, u.display_name, u.role, u.is_active, 
                 u.last_sign_in_at, u.created_at,
                 COUNT(DISTINCT tu.tenant_id) as tenant_count
          FROM users u
          LEFT JOIN tenant_users tu ON u.id = tu.user_id
          GROUP BY u.id, u.uid, u.email, u.display_name, u.role, u.is_active, 
                   u.last_sign_in_at, u.created_at
          ORDER BY u.created_at DESC
          LIMIT @pageSize OFFSET @offset
        '''),
        parameters: {'pageSize': pageSize, 'offset': (page - 1) * pageSize},
      );

      final users = result.map((row) {
        final map = row.toColumnMap();
        return {
          'id': map['id'],
          'uid': map['uid'],
          'email': map['email'],
          'displayName': map['display_name'],
          'role': map['role'],
          'isActive': map['is_active'],
          'lastSignInAt': map['last_sign_in_at'] != null
              ? (map['last_sign_in_at'] as DateTime).toIso8601String()
              : null,
          'createdAt': (map['created_at'] as DateTime).toIso8601String(),
          'tenantCount': map['tenant_count'],
        };
      }).toList();

      // Get total count
      final countResult = await _userDb.execute(
        Sql.named('SELECT COUNT(*) FROM users'),
      );
      final total = countResult.first[0] as int;

      return _jsonResponse({
        'success': true,
        'users': users,
        'pagination': {
          'page': page,
          'pageSize': pageSize,
          'total': total,
          'pages': (total / pageSize).ceil(),
        },
      });
    } catch (e) {
      _logger.severe('Error listing users: $e');
      return _handleError(e);
    }
  }

  /// Get user details
  Future<Response> _getUserDetails(Request request) async {
    try {
      _checkSuperUser(request);

      final userId = request.params['userId'];
      if (userId == null) {
        return _errorResponse('User ID is required', 400);
      }

      final result = await _userDb.execute(
        Sql.named('''
          SELECT u.*
          FROM users u
          WHERE u.id = @userId OR u.uid = @userId
        '''),
        parameters: {'userId': userId},
      );

      if (result.isEmpty) {
        return _errorResponse('User not found', 404);
      }

      final user = result.first.toColumnMap();

      // Get tenant associations
      final tenantsResult = await _userDb.execute(
        Sql.named('''
          SELECT tu.tenant_id, tu.role, tu.joined_at
          FROM tenant_users tu
          WHERE tu.user_id = @userId
        '''),
        parameters: {'userId': user['id']},
      );

      final tenants = tenantsResult.map((row) {
        final map = row.toColumnMap();
        return {
          'tenantId': map['tenant_id'],
          'role': map['role'],
          'joinedAt': (map['joined_at'] as DateTime).toIso8601String(),
        };
      }).toList();

      return _jsonResponse({
        'success': true,
        'user': {
          ...user,
          'createdAt': (user['created_at'] as DateTime).toIso8601String(),
          'updatedAt': (user['updated_at'] as DateTime).toIso8601String(),
          'lastSignInAt': user['last_sign_in_at'] != null
              ? (user['last_sign_in_at'] as DateTime).toIso8601String()
              : null,
          'tenants': tenants,
        },
      });
    } catch (e) {
      _logger.severe('Error getting user details: $e');
      return _handleError(e);
    }
  }

  /// Update user status
  Future<Response> _updateUserStatus(Request request) async {
    try {
      _checkSuperUser(request);

      final userId = request.params['userId'];
      if (userId == null) {
        return _errorResponse('User ID is required', 400);
      }

      final body = jsonDecode(await request.readAsString());
      final isActive = body['isActive'] as bool?;

      if (isActive == null) {
        return _errorResponse('isActive is required', 400);
      }

      await _userDb.execute(
        Sql.named('''
          UPDATE users 
          SET is_active = @isActive, updated_at = NOW()
          WHERE id = @userId OR uid = @userId
        '''),
        parameters: {'userId': userId, 'isActive': isActive},
      );

      return _jsonResponse({
        'success': true,
        'message': 'User status updated successfully',
        'isActive': isActive,
      });
    } catch (e) {
      _logger.severe('Error updating user status: $e');
      return _handleError(e);
    }
  }

  /// Search users
  Future<Response> _searchUsers(Request request) async {
    try {
      _checkSuperUser(request);

      final query = request.url.queryParameters['q'] ?? '';
      if (query.isEmpty) {
        return _errorResponse('Search query is required', 400);
      }

      final result = await _userDb.execute(
        Sql.named('''
          SELECT id, uid, email, display_name, role, is_active
          FROM users
          WHERE email ILIKE @query 
             OR display_name ILIKE @query
          ORDER BY created_at DESC
          LIMIT 20
        '''),
        parameters: {'query': '%$query%'},
      );

      final users = result.map((row) {
        final map = row.toColumnMap();
        return {
          'id': map['id'],
          'uid': map['uid'],
          'email': map['email'],
          'displayName': map['display_name'],
          'role': map['role'],
          'isActive': map['is_active'],
        };
      }).toList();

      return _jsonResponse({
        'success': true,
        'users': users,
        'total': users.length,
      });
    } catch (e) {
      _logger.severe('Error searching users: $e');
      return _handleError(e);
    }
  }

  // ========================================================================
  // SYSTEM METRICS & STATS
  // ========================================================================

  /// Get system-wide metrics
  Future<Response> _getSystemMetrics(Request request) async {
    try {
      _checkSuperUser(request);

      // Tenant metrics
      final tenantMetrics = await _db.execute(
        Sql.named('''
          SELECT 
            COUNT(*) as total_tenants,
            COUNT(CASE WHEN subscription->>'plan' = 'sandbox' THEN 1 END) as sandbox_tenants,
            COUNT(CASE WHEN subscription->>'plan' = 'standard' THEN 1 END) as standard_tenants,
            COUNT(CASE WHEN subscription->>'plan' = 'enhanced' THEN 1 END) as enhanced_tenants,
            COUNT(CASE WHEN subscription->>'plan' = 'enterprise' THEN 1 END) as enterprise_tenants,
            COUNT(CASE WHEN is_active = true THEN 1 END) as active_tenants,
            (SELECT COUNT(*) FROM flags) as total_flags,
            (SELECT COUNT(*) FROM flags WHERE status = 'active') as active_flags,
            (SELECT COUNT(*) FROM projects) as total_projects
          FROM tenants
        '''),
      );

      // User metrics
      final userMetrics = await _userDb.execute(
        Sql.named('''
          SELECT 
            COUNT(*) as total_users,
            COUNT(CASE WHEN is_active = true THEN 1 END) as active_users,
            COUNT(DISTINCT COALESCE(tenant_id, organization_id)) as total_tenants
          FROM users
        '''),
      );

      // Admin metrics
      final adminMetrics = await _db.execute(
        Sql.named('''
          SELECT COUNT(*) as total_admins
          FROM admin_users 
          WHERE is_active = true
        '''),
      );

      final tenantRow = tenantMetrics.first;
      final userRow = userMetrics.first;
      final adminCount = adminMetrics.isNotEmpty ? adminMetrics.first[0] : 0;

      return _jsonResponse({
        'success': true,
        'metrics': {
          'tenants': {
            'total': tenantRow[0],
            'sandbox': tenantRow[1],
            'standard': tenantRow[2],
            'enhanced': tenantRow[3],
            'enterprise': tenantRow[4],
            'active': tenantRow[5],
          },
          'flags': {'total': tenantRow[6], 'active': tenantRow[7]},
          'projects': {'total': tenantRow[8]},
          'users': {'total': userRow[0], 'active': userRow[1]},
          'tenants_from_users': {'total': userRow[2]},
          'admins': {'total': adminCount},
          'generatedAt': DateTime.now().toUtc().toIso8601String(),
        },
      });
    } catch (e) {
      _logger.severe('Error getting system metrics: $e');
      return _handleError(e);
    }
  }

  /// Get recent activity
  Future<Response> _getRecentActivity(Request request) async {
    try {
      _checkSuperUser(request);

      final limit =
          int.tryParse(request.url.queryParameters['limit'] ?? '10') ?? 10;

      // Recent tenants
      final recentTenants = await _db.execute(
        Sql.named('''
          SELECT 'tenant' as type, id, name as title, created_at
          FROM tenants
          ORDER BY created_at DESC
          LIMIT @limit
        '''),
        parameters: {'limit': limit},
      );

      // Recent users
      final recentUsers = await _userDb.execute(
        Sql.named('''
          SELECT 'user' as type, id, display_name as title, created_at
          FROM users
          ORDER BY created_at DESC
          LIMIT @limit
        '''),
        parameters: {'limit': limit},
      );

      final activities = [
        ...recentTenants.map((row) {
          final map = row.toColumnMap();
          return {
            'type': map['type'],
            'id': map['id'],
            'title': map['title'],
            'timestamp': (map['created_at'] as DateTime).toIso8601String(),
          };
        }),
        ...recentUsers.map((row) {
          final map = row.toColumnMap();
          return {
            'type': map['type'],
            'id': map['id'],
            'title': map['title'],
            'timestamp': (map['created_at'] as DateTime).toIso8601String(),
          };
        }),
      ];

      // Sort by timestamp
      activities.sort(
        (a, b) =>
            (b['timestamp'] as String).compareTo(a['timestamp'] as String),
      );

      return _jsonResponse({
        'success': true,
        'activities': activities.take(limit).toList(),
      });
    } catch (e) {
      _logger.severe('Error getting recent activity: $e');
      return _handleError(e);
    }
  }

  // ========================================================================
  // MAINTENANCE
  // ========================================================================

  /// Cleanup expired data
  Future<Response> _cleanupExpiredData(Request request) async {
    try {
      _checkSuperUser(request);

      // Cleanup expired sandbox projects
      final expiredProjects = await _db.execute(
        Sql.named('''
          DELETE FROM projects 
          WHERE is_sandbox = true AND sandbox_expires_at < NOW()
        '''),
      );

      // Cleanup expired invitations
      final expiredInvitations = await _userDb.execute(
        Sql.named('''
          DELETE FROM user_invitations 
          WHERE expires_at < NOW() AND accepted_at IS NULL
        '''),
      );

      // Cleanup expired admin sessions
      final expiredSessions = await _db.execute(
        Sql.named('DELETE FROM admin_sessions WHERE expires_at < NOW()'),
      );

      return _jsonResponse({
        'success': true,
        'message': 'Cleanup completed successfully',
        'deletedRecords': {
          'projects': expiredProjects.affectedRows,
          'invitations': expiredInvitations.affectedRows,
          'sessions': expiredSessions.affectedRows,
        },
      });
    } catch (e) {
      _logger.severe('Error cleaning up expired data: $e');
      return _handleError(e);
    }
  }

  // ========================================================================
  // HELPERS
  // ========================================================================

  void _checkSuperUser(Request request) {
    final role = request.context['role'] as String?;
    if (role != 'super_user') {
      throw Exception('Super user access required');
    }
  }

  Response _jsonResponse(dynamic body, {int statusCode = 200}) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Response _errorResponse(String message, [int statusCode = 400]) {
    return Response(
      statusCode,
      body: jsonEncode({'error': message}),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Response _handleError(Object e) {
    if (e.toString().contains('Super user access required')) {
      return _errorResponse('Super user access required', 403);
    }
    return _errorResponse('Internal server error: $e', 500);
  }
}
