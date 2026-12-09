/// Admin Management Controller for DartCloudFunctions
/// Handles admin user CRUD and admin session operations.
/// Location: api/lib/modules/admin_auth/admin_controller.dart
import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/admin_auth/admin_role_policy.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_http_utils.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_service.dart';
import 'package:dartcloudfunctions_core/entities/admin_user.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class AdminController {
  final AdminService _service;
  final LOGGING.Logger _logger = LOGGING.Logger('AdminController');

  AdminController(this._service);

  // Public getters for routes: Admin User Management
  Handler get listAdmins => _listAdmins;
  Handler get getAdminProfile => _getAdminProfile;
  Handler get updateAdminRole => _updateAdminRole;
  Handler get deactivateAdmin => _deactivateAdmin;
  Handler get activateAdmin => _activateAdmin;
  Handler get getAdminStats => _getAdminStats;
  Handler get getSessionStats => _getSessionStats;
  Handler get getActiveSessions => _getActiveSessions;
  Handler get logout => _logout;

  Map<String, dynamic> _serializeAdminProfile(
    Request request,
    AdminUser admin,
  ) {
    final data = admin.toJson();
    final avatarUrl = admin.photoUrl == null || admin.photoUrl!.isEmpty
        ? null
        : AvatarHttpUtils.buildAbsoluteUrl(
            request,
            '/api/v1/admin/settings/${admin.userId}/avatar',
            cacheVersion: admin.updatedAt.millisecondsSinceEpoch.toString(),
          );
    data['photoUrl'] = avatarUrl;
    data['avatarUrl'] = avatarUrl;
    return data;
  }

  /// List all admin users (super_user only)
  Future<Response> _listAdmins(Request request) async {
    try {
      final role = request.context['role'] as String?;
      if (role != 'super_user') {
        return _errorResponse('Super user access required', 403);
      }

      final admins = await _service.getAllAdminUsers();

      return _jsonResponse({
        'success': true,
        'admins': admins.map((a) => a.toJson()).toList(),
        'total': admins.length,
      });
    } catch (e) {
      _logger.severe('Error listing admins: $e');
      return _errorResponse('Failed to list admins: $e');
    }
  }

  /// Get current admin profile
  Future<Response> _getAdminProfile(Request request) async {
    try {
      final userId = request.context['userId'] as String?;
      if (userId == null) {
        return _errorResponse('Authentication required', 401);
      }

      final admin = await _service.getAdminById(userId);
      if (admin == null) {
        return _errorResponse('Profile not found', 404);
      }

      return _jsonResponse({
        'success': true,
        'profile': _serializeAdminProfile(request, admin),
      });
    } catch (e) {
      _logger.severe('Error getting admin profile: $e');
      return _errorResponse('Failed to get profile: $e');
    }
  }

  /// Update admin role (super_user only)
  Future<Response> _updateAdminRole(Request request) async {
    try {
      final role = request.context['role'] as String?;
      if (role != 'super_user') {
        return _errorResponse('Super user access required', 403);
      }

      final targetUserId = request.params['userId'];
      final currentUserId = request.context['userId'] as String?;

      if (targetUserId == currentUserId) {
        return _errorResponse('Cannot modify your own role', 400);
      }

      final body = jsonDecode(await request.readAsString());
      final newRole = (body['role'] ?? '').toString().trim();

      if (newRole.isEmpty) {
        return _errorResponse('Role is required', 400);
      }

      if (!AdminUser.validRoles.contains(newRole)) {
        return _jsonResponse({
          'error': 'Invalid role',
          'validRoles': AdminUser.validRoles,
        }, statusCode: 400);
      }

      final targetAdmin = await _service.getAdminById(targetUserId!);
      if (targetAdmin != null && targetAdmin.role == 'super_user') {
        return _errorResponse("Cannot change another super user's role", 403);
      }
      if (newRole == 'super_user' &&
          (targetAdmin == null ||
              !isAllowedSuperUserEmail(targetAdmin.email))) {
        return _errorResponse(
          'Super user access is restricted to approved emails',
          403,
        );
      }

      final updatedAdmin = await _service.updateAdminRole(
        targetUserId,
        newRole,
      );

      if (updatedAdmin == null) {
        return _errorResponse('Admin user not found', 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'Admin role updated successfully',
        'admin': updatedAdmin.toJson(),
      });
    } catch (e) {
      _logger.severe('Error updating admin role: $e');
      return _errorResponse('Failed to update role: $e');
    }
  }

  /// Deactivate admin (super_user only)
  Future<Response> _deactivateAdmin(Request request) async {
    try {
      final role = request.context['role'] as String?;
      if (role != 'super_user') {
        return _errorResponse('Super user access required', 403);
      }

      final targetUserId = request.params['userId'];
      final currentUserId = request.context['userId'] as String?;

      if (targetUserId == currentUserId) {
        return _errorResponse('Cannot deactivate your own account', 400);
      }

      final targetAdmin = await _service.getAdminById(targetUserId!);
      if (targetAdmin != null && targetAdmin.role == 'super_user') {
        return _errorResponse('Cannot deactivate another super user', 403);
      }

      final updatedAdmin = await _service.deactivateAdmin(targetUserId);

      if (updatedAdmin == null) {
        return _errorResponse('Admin user not found', 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'Admin deactivated successfully',
        'admin': updatedAdmin.toJson(),
      });
    } catch (e) {
      _logger.severe('Error deactivating admin: $e');
      return _errorResponse('Failed to deactivate admin: $e');
    }
  }

  /// Activate admin (super_user only)
  Future<Response> _activateAdmin(Request request) async {
    try {
      final role = request.context['role'] as String?;
      if (role != 'super_user') {
        return _errorResponse('Super user access required', 403);
      }

      final targetUserId = request.params['userId'];

      final updatedAdmin = await _service.activateAdmin(targetUserId!);

      if (updatedAdmin == null) {
        return _errorResponse('Admin user not found', 404);
      }

      return _jsonResponse({
        'success': true,
        'message': 'Admin activated successfully',
        'admin': updatedAdmin.toJson(),
      });
    } catch (e) {
      _logger.severe('Error activating admin: $e');
      return _errorResponse('Failed to activate admin: $e');
    }
  }

  /// Get admin statistics
  Future<Response> _getAdminStats(Request request) async {
    try {
      final stats = await _service.getAdminStatistics();
      return _jsonResponse({'success': true, 'statistics': stats});
    } catch (e) {
      _logger.severe('Error getting admin stats: $e');
      return _errorResponse('Failed to get statistics: $e');
    }
  }

  /// Get session statistics
  Future<Response> _getSessionStats(Request request) async {
    try {
      final stats = await _service.getSessionStatistics();
      return _jsonResponse({'success': true, 'statistics': stats});
    } catch (e) {
      _logger.severe('Error getting session stats: $e');
      return _errorResponse('Failed to get session statistics: $e');
    }
  }

  /// Get active sessions
  Future<Response> _getActiveSessions(Request request) async {
    try {
      final role = request.context['role'] as String?;
      if (role != 'super_user') {
        return _errorResponse('Super user access required', 403);
      }

      final sessions = await _service.getActiveSessions();

      return _jsonResponse({
        'success': true,
        'sessions': sessions,
        'total': sessions.length,
      });
    } catch (e) {
      _logger.severe('Error getting active sessions: $e');
      return _errorResponse('Failed to get active sessions: $e');
    }
  }

  /// Logout
  Future<Response> _logout(Request request) async {
    try {
      final userId = request.context['userId'] as String?;

      if (userId != null) {
        await _service.invalidateSession(userId);
        _logger.info('Admin logged out: $userId');
      }

      return _jsonResponse({'success': true, 'message': 'Logout successful'});
    } catch (e) {
      _logger.warning('Error during logout: $e');
      return _jsonResponse({'success': true, 'message': 'Logout successful'});
    }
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
