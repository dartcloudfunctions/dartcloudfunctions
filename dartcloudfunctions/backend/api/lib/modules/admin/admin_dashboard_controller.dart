import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/admin/admin_dashboard_service.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_http_utils.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_core/entities/admin_user.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';

class DashboardController {
  final DashboardService service;
  final AvatarService? _avatarService;

  final PostgresPool dbPool;
  final LOGGING.Logger _logger = LOGGING.Logger('Admin DashboardController');
  DashboardController(this.service, this._avatarService, this.dbPool);

  String? _avatarUrlForAdmin(Request request, AdminUser adminUser) {
    if (adminUser.photoUrl == null || adminUser.photoUrl!.isEmpty) {
      return null;
    }

    return AvatarHttpUtils.buildAbsoluteUrl(
      request,
      '/api/v1/admin/settings/${adminUser.userId}/avatar',
      cacheVersion: adminUser.updatedAt.millisecondsSinceEpoch.toString(),
    );
  }

  bool _isAdminWriter(String? role) {
    return role == 'admin' || role == 'super_user';
  }

  bool _canAccessOwnRecordOrAdmin(
    Request request,
    String targetUserId, {
    bool requiresWrite = false,
  }) {
    final currentUserId = request.context['userId'] as String?;
    final currentRole = request.context['role'] as String?;

    if (currentUserId == null) {
      return false;
    }

    if (currentUserId == targetUserId) {
      return true;
    }

    if (!requiresWrite) {
      return _isAdminWriter(currentRole);
    }

    return _isAdminWriter(currentRole);
  }

  // ========================================================================
  // FUNCTIONS ENDPOINTS
  // ========================================================================

  Future<Response> listFunctions(Request request) async {
    try {
      final params = request.url.queryParameters;
      final page = int.tryParse(params['page'] ?? '1') ?? 1;
      final limit = (int.tryParse(params['limit'] ?? '20') ?? 20).clamp(1, 100);

      final result = await service.listFunctions(
        page: page,
        limit: limit,
        status: params['status'],
        search: params['search'],
        tenantId: params['tenantId'],
        sortBy: params['sortBy'] ?? 'created_at',
        sortOrder: params['sortOrder'] ?? 'desc',
      );

      final totalCount = result['totalCount'] as int;

      return _jsonResponse({
        'success': true,
        'data': result['data'],
        'pagination': _buildPagination(page, limit, totalCount),
        'filters': params,
      });
    } catch (e) {
      return _handleError('listFunctions', e);
    }
  }

  Future<Response> getFunction(Request request, String id) async {
    try {
      final function = await service.getFunctionById(id);
      if (function == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'Function not found',
        }, statusCode: 404);
      }
      return _jsonResponse({'success': true, 'data': function});
    } catch (e) {
      return _handleError('getFunction', e);
    }
  }

  // ========================================================================
  // USERS ENDPOINTS
  // ========================================================================

  Future<Response> listUsers(Request request) async {
    try {
      final params = request.url.queryParameters;
      final page = int.tryParse(params['page'] ?? '1') ?? 1;
      final limit = (int.tryParse(params['limit'] ?? '20') ?? 20).clamp(1, 100);

      bool? isActive;
      if (params['isActive'] != null) {
        isActive = params['isActive']!.toLowerCase() == 'true';
      }

      final result = await service.listUsers(
        page: page,
        limit: limit,
        userType: params['userType'],
        role: params['role'],
        isActive: isActive,
        search: params['search'],
        organizationId: params['organizationId'],
        sortBy: params['sortBy'] ?? 'created_at',
        sortOrder: params['sortOrder'] ?? 'desc',
      );

      final totalCount = result['totalCount'] as int;

      return _jsonResponse({
        'success': true,
        'data': result['data'],
        'pagination': _buildPagination(page, limit, totalCount),
        'statistics': result['statistics'],
        'filters': params,
      });
    } catch (e) {
      return _handleError('listUsers', e);
    }
  }

  Future<Response> getUser(Request request, String id) async {
    try {
      final user = await service.getUserById(id);
      if (user == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'User not found',
        }, statusCode: 404);
      }
      return _jsonResponse({'success': true, 'data': user});
    } catch (e) {
      return _handleError('getUser', e);
    }
  }

  // ========================================================================
  // SYSTEM ADMIN ROLE ENDPOINTS
  // ========================================================================

  Future<Response> getSystemAdminRole(Request request, String userId) async {
    try {
      final role = await service.getSystemAdminRole(userId);

      if (role == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'Admin user not found',
        }, statusCode: 404);
      }

      return _jsonResponse({
        'success': true,
        'data': {'userId': userId, 'role': role},
      });
    } catch (e) {
      return _handleError('getSystemAdminRole', e);
    }
  }

  Future<Response> updateSystemAdminRole(Request request, String userId) async {
    try {
      final body = await request.readAsString();
      if (body.isEmpty) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'Body required',
        }, statusCode: 400);
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final newRole = data['role'] as String?;

      if (newRole == null || newRole.isEmpty) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'Role field is required',
        }, statusCode: 400);
      }

      // Call service (validation happens inside service)
      final updatedAdmin = await service.updateSystemAdminRole(userId, newRole);

      if (updatedAdmin == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'Admin user not found',
        }, statusCode: 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'System Admin role updated successfully',
        'data': updatedAdmin.toJson(),
      });
    } on ArgumentError catch (e) {
      // Catch the validation error thrown by the service
      return _jsonResponse({
        'error': 'Bad Request',
        'message': e.message,
      }, statusCode: 400);
    } catch (e) {
      return _handleError('updateSystemAdminRole', e);
    }
  }

  Future<Response> updateUserStatus(Request request, String id) async {
    try {
      if (!_isAdminWriter(request.context['role'] as String?)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'Admin privileges are required to update user status',
        }, statusCode: 403);
      }

      final body = await request.readAsString();

      if (body.isEmpty) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'Request body is required',
        }, statusCode: 400);
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final isActive = data['isActive'];

      if (isActive == null || isActive is! bool) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'isActive (boolean) is required',
        }, statusCode: 400);
      }

      final updatedUser = await service.updateUserStatus(id, isActive);

      if (updatedUser == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'User not found',
        }, statusCode: 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'User status updated successfully',
        'data': updatedUser,
      });
    } catch (e, st) {
      print('updateUserStatus failed $e, $st');
      return _handleError('updateUserStatus', e);
    }
  }

  Future<Response> updateUserRole(Request request, String id) async {
    try {
      if (!_isAdminWriter(request.context['role'] as String?)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'Admin privileges are required to update user roles',
        }, statusCode: 403);
      }

      final body = await request.readAsString();

      if (body.isEmpty) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'Request body is required',
        }, statusCode: 400);
      }

      final data = jsonDecode(body) as Map<String, dynamic>;
      final role = data['role']?.toString().trim();

      if (role == null || role.isEmpty) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'role is required',
        }, statusCode: 400);
      }

      final updatedUser = await service.updateUserRole(id, role);

      if (updatedUser == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'User not found',
        }, statusCode: 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'User role updated successfully',
        'data': updatedUser,
      });
    } on ArgumentError catch (e) {
      return _jsonResponse({
        'error': 'Bad Request',
        'message': e.message,
      }, statusCode: 400);
    } catch (e, st) {
      print('updateUserRole failed $e, $st');
      return _handleError('updateUserRole', e);
    }
  }

  // ========================================================================
  // ADMIN SETTINGS & STATS ENDPOINTS
  // ========================================================================

  Future<Response> getUserSettings(Request request, String userId) async {
    try {
      if (!_canAccessOwnRecordOrAdmin(request, userId)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'You can only view your own settings',
        }, statusCode: 403);
      }

      final adminUser = await service.getAdminById(userId);

      if (adminUser == null) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'Admin user not found',
        }, statusCode: 404);
      }

      final settings = {
        'general': {
          'displayName': adminUser.displayName,
          'email': adminUser.email,
          'photoUrl': _avatarUrlForAdmin(request, adminUser),
          'avatarUrl': _avatarUrlForAdmin(request, adminUser),
          'phone': adminUser.phone,
          'language': adminUser.language,
        },
        'role': adminUser.role,
        'ssoProvider': adminUser.ssoProvider,
        'createdAt': adminUser.createdAt.toIso8601String(),
      };

      return _jsonResponse({'success': true, 'data': settings});
    } catch (e) {
      return _handleError('getUserSettings', e);
    }
  }

  Future<Response> updateGeneralSettings(Request request, String userId) async {
    try {
      if (!_canAccessOwnRecordOrAdmin(request, userId, requiresWrite: true)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'You can only update your own settings',
        }, statusCode: 403);
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final updatedAdmin = await service.updateGeneralSettings(userId, data);

      return _jsonResponse({
        'success': true,
        'message': 'Settings updated successfully',
        'data': updatedAdmin?.toJson(),
      });
    } catch (e) {
      return _handleError('updateGeneralSettings', e);
    }
  }

  /// Upload admin avatar via multipart/form-data.
  Future<Response> uploadAvatar(Request request, String uid) async {
    try {
      if (_avatarService == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar service not configured'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      final targetUserId = uid;
      // Extract from flat context provided by AdminAuthMiddleware
      final currentUserId = request.context['userId'] as String?;
      final userRole = request.context['role'] as String?;

      // 1. Permission Check
      if (currentUserId != targetUserId) {
        // Allow if current user is an admin or super_user
        if (!_isAdminWriter(userRole)) {
          return Response.forbidden(
            jsonEncode({'error': 'Cannot upload avatar for another user'}),
            headers: {
              HttpHeaders.contentTypeHeader: ContentType.json.toString(),
            },
          );
        }
      }

      final payload = await AvatarHttpUtils.parseMultipartAvatarUpload(request);
      if (!_avatarService.isValidContentType(payload.contentType)) {
        return Response.badRequest(
          body: jsonEncode({
            'error': 'Invalid content type: ${payload.contentType}',
            'allowed': AvatarService.allowedTypes,
          }),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      if (payload.bytes.length > AvatarService.maxSizeBytes) {
        return Response.badRequest(
          body: jsonEncode({
            'error': 'File too large',
            'size': payload.bytes.length,
            'maxSize': AvatarService.maxSizeBytes,
          }),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      // 4. Delete old avatar if exists (Cleanup)
      final existingUser = await service.getAdminById(targetUserId);
      if (existingUser?.photoUrl != null) {
        try {
          await _avatarService.deleteObject(existingUser!.photoUrl!);
        } catch (e) {
          _logger.warning('Failed to delete old avatar: $e');
        }
      }

      // 5. Upload to GCS using the new specific Admin function
      final uploadResult = await _avatarService.uploadAdminAvatar(
        userId: targetUserId,
        bytes: payload.bytes,
        contentType: payload.contentType,
      );

      // 6. Update database - FIXED SQL SYNTAX
      final connection = await dbPool.getAppConnection();
      await connection.execute(
        Sql.named(
          'UPDATE admin_users SET photo_url=@photoUrl, updated_at=NOW() WHERE user_id=@uid',
        ),
        parameters: {
          'photoUrl': uploadResult['objectPath'],
          'uid': targetUserId,
        },
      );

      final refreshedAdmin = await service.getAdminById(targetUserId);
      return Response.ok(
        jsonEncode({
          'success': true,
          'avatar_url': refreshedAdmin == null
              ? null
              : _avatarUrlForAdmin(request, refreshedAdmin),
          'size': uploadResult['size'],
          'contentType': uploadResult['contentType'],
        }),
        headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
      );
    } catch (e) {
      _logger.warning('Error uploading admin avatar: ${e.toString()}');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Upload failed: ${e.toString()}'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Get avatar for Admin
  Future<Response> getAvatar(Request request, String uid) async {
    try {
      if (_avatarService == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar service not configured'}),
        );
      }

      // Use the uid passed from the route
      final user = await service.getAdminById(uid);

      if (user == null || user.photoUrl == null) {
        return Response.notFound(jsonEncode({'error': 'Avatar not found'}));
      }

      final avatarData = await _avatarService.getAvatarBytes(user.photoUrl!);
      final bytes = avatarData['bytes'] as Uint8List;
      final contentType = avatarData['contentType'] as String;

      return Response.ok(
        bytes,
        headers: {
          HttpHeaders.contentTypeHeader: contentType,
          HttpHeaders.contentLengthHeader: bytes.length.toString(),
          'Cache-Control': 'private, max-age=3600',
        },
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Delete admin avatar
  Future<Response> deleteAvatar(Request request, String uid) async {
    try {
      if (!_canAccessOwnRecordOrAdmin(request, uid, requiresWrite: true)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'You can only delete your own avatar',
        }, statusCode: 403);
      }

      final user = await service.getAdminById(uid);
      if (user?.photoUrl != null) {
        await _avatarService?.deleteObject(user!.photoUrl!);
      }

      final connection = await dbPool.getAppConnection();
      await connection.execute(
        Sql.named(
          'UPDATE admin_users SET photo_url=NULL, updated_at=NOW() WHERE user_id=@uid',
        ),
        parameters: {'uid': uid},
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Avatar deleted',
          'avatar_url': null,
        }),
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  Future<Response> updatePreferences(Request request, String userId) async {
    try {
      if (!_canAccessOwnRecordOrAdmin(request, userId, requiresWrite: true)) {
        return _jsonResponse({
          'error': 'Forbidden',
          'message': 'You can only update your own preferences',
        }, statusCode: 403);
      }

      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final preferences = data['preferences'] as Map<String, dynamic>?;

      if (preferences == null) {
        return _jsonResponse({
          'error': 'Bad Request',
          'message': 'Preferences object is required',
        }, statusCode: 400);
      }

      final success = await service.updatePreferences(userId, preferences);
      if (!success) {
        return _jsonResponse({
          'error': 'Not Found',
          'message': 'User not found',
        }, statusCode: 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'Preferences updated successfully',
      });
    } catch (e) {
      return _handleError('updatePreferences', e);
    }
  }

  Future<Response> getDashboardStats(Request request) async {
    try {
      final stats = await service.getDashboardStats();
      return _jsonResponse({'success': true, 'data': stats});
    } catch (e) {
      return _handleError('getDashboardStats', e);
    }
  }

  // ========================================================================
  // HELPERS
  // ========================================================================

  Response _jsonResponse(dynamic body, {int statusCode = 200}) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Response _handleError(String context, Object e) {
    print('Error in $context: $e');
    return _jsonResponse({
      'error': 'Internal Server Error',
      'message': e.toString(),
    }, statusCode: 500);
  }

  Map<String, dynamic> _buildPagination(int page, int limit, int totalCount) {
    return {
      'page': page,
      'limit': limit,
      'totalCount': totalCount,
      'totalPages': (totalCount / limit).ceil(),
      'hasNext': page * limit < totalCount,
      'hasPrevious': page > 1,
    };
  }
}
