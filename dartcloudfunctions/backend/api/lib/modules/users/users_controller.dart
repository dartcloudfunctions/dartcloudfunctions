import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_http_utils.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_core/entities/user.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:postgres/postgres.dart';
import 'users_service.dart';

class UserController {
  final UserService _userService;
  final NotificationService _notificationService;
  final AvatarService? _avatarService;
  final PostgresPool dbPool;
  final LOGGING.Logger _logger = LOGGING.Logger('UsersController');
  UserController(
    this._userService,
    this._notificationService,
    this._avatarService,
    this.dbPool,
  );
  String _getUidFromRequest(Request req) {
    final userCtx = req.context['user'] as Map<String, dynamic>?;
    final uid =
        userCtx?['uid']?.toString() ??
        userCtx?['user_id']?.toString() ??
        userCtx?['sub']?.toString() ??
        req.context['uid']?.toString();
    if (uid == null || uid.isEmpty) {
      throw Exception('Unauthorized: No UID in request context');
    }
    return uid;
  }

  String? _getActiveTenantIdFromRequest(Request req) {
    final userCtx = req.context['user'] as Map<String, dynamic>?;
    final tenantId =
        userCtx?['tenant_id']?.toString() ??
        userCtx?['canonical_tenant_id']?.toString();
    if (tenantId == null || tenantId.isEmpty) {
      return null;
    }
    return tenantId;
  }

  String? _normalizeInviteRole(String role) {
    final normalized = role.trim().toLowerCase();
    const allowed = {'admin', 'editor', 'viewer'};
    return allowed.contains(normalized) ? normalized : null;
  }

  Map<String, dynamic> _serializeUser(Request req, UserModel user) {
    final data = user.toJson();
    final avatarUrl = _avatarUrlForUser(req, user);
    data['photo_url'] = avatarUrl;
    data['avatar_url'] = avatarUrl;
    return data;
  }

  String? _avatarUrlForUser(Request req, UserModel user) {
    if (user.photoUrl == null || user.photoUrl!.isEmpty) {
      return null;
    }

    return AvatarHttpUtils.buildAbsoluteUrl(
      req,
      '/api/v1/me/avatar',
      cacheVersion: user.updatedAt.millisecondsSinceEpoch.toString(),
    );
  }

  // --- 1. PROFILE & INFO ---

  /// Get user by UID (Passed secure UID)
  Future<Response> getUserByUid(Request req, String uid) async {
    try {
      final user = await _userService.getUserByUid(uid);
      if (user == null) {
        return Response.notFound(jsonEncode({'error': 'User not found'}));
      }
      return Response.ok(
        jsonEncode(_serializeUser(req, user)),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Get tenant for user (Passed secure UID)
  Future<Response> getTenantForUser(Request req, String uid) async {
    try {
      final tenant = await _userService.getTenantForUser(
        uid,
        tenantId: _getActiveTenantIdFromRequest(req),
      );
      if (tenant == null) {
        return Response.notFound(jsonEncode({'error': 'Tenant not found'}));
      }
      return Response.ok(
        jsonEncode(tenant),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // Backward-compatible alias.
  Future<Response> getOrganizationForUser(Request req, String uid) {
    return getTenantForUser(req, uid);
  }

  Future<Response> getTenantMemberships(Request req, String uid) async {
    try {
      final memberships = await _userService.getUserTenantMemberships(uid);
      return Response.ok(
        jsonEncode(
          successResponse(
            data: memberships,
            message: 'Tenant memberships retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Update user profile (Passed secure UID)
  Future<Response> updateUserProfile(Request req, String uid) async {
    try {
      final body = await req.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      final updatedUser = await _userService.updateUserProfile(uid, data);

      // âœ… Trigger Notification
      final userContext = req.context['user'] as Map<String, dynamic>?;
      final tenantId = userContext?['tenant_id'];

      if (tenantId != null) {
        _notificationService.sendNotification(
          tenantId: tenantId,
          type: NotifType.newUser, // Or a specific 'ProfileUpdate' type
          message: 'User ${updatedUser?.email} profile updated.',
        );
      }

      return Response.ok(
        jsonEncode({
          'user': updatedUser == null ? null : _serializeUser(req, updatedUser),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // --- 2. SECURITY (Password & Devices) ---

  /// Change Password (Passed secure UID)
  Future<Response> changePassword(Request req, String uid) async {
    try {
      final body = jsonDecode(await req.readAsString());
      final newPassword = body['password'];

      if (newPassword == null || newPassword.toString().length < 6) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Password too short'}),
        );
      }

      await _userService.changePassword(uid, newPassword);
      return Response.ok(jsonEncode({'message': 'Password updated'}));
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Get list of devices (Passed secure UID)
  Future<Response> getConnectedDevices(Request req, String uid) async {
    try {
      final devices = await _userService.getConnectedDevices(uid);
      return Response.ok(
        jsonEncode({'devices': devices.map((d) => d.toJson()).toList()}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Revoke a device (Passed secure UID)
  Future<Response> revokeDevice(Request req, String uid) async {
    try {
      // The deviceId is still in the URL because it identifies WHICH device to remove
      final deviceId = req.params['deviceId']!;

      await _userService.revokeDevice(uid, deviceId);
      return Response.ok(jsonEncode({'message': 'Device access revoked'}));
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // --- 3. AVATAR OPERATIONS ---
  // Add avatar methods
  /// Upload avatar via multipart/form-data and upload to GCS.
  Future<Response> uploadAvatar(Request request, String uid) async {
    try {
      if (_avatarService == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar service not configured'}),
        );
      }

      // --- FIX STARTS HERE ---
      // Extract the map your middleware created
      final userCtx = request.context['user'] as Map<String, dynamic>? ?? {};

      // Use the keys defined in your Middleware
      final tenantId =
          userCtx['tenant_id'] as String?; // Note: middleware uses 'tenant_id'
      final userId = uid; // This is the 'uid' passed from the route param
      // --- FIX ENDS HERE ---

      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode({
            'error':
                'Tenant context required. Check if user belongs to a tenant.',
          }),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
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

      // Delete old avatar if exists
      final existingUser = await _userService.getUserByUid(userId);
      if (existingUser?.photoUrl != null) {
        try {
          await _avatarService.deleteObject(existingUser!.photoUrl!);
        } catch (e) {
          _logger.warning('Failed to delete old avatar: $e');
        }
      }

      // Upload to GCS
      final uploadResult = await _avatarService.uploadAvatar(
        tenantId: tenantId,
        userId: userId,
        bytes: payload.bytes,
        contentType: payload.contentType,
      );

      final connection = await dbPool.getUserConnection();
      await connection.execute(
        Sql.named(
          'UPDATE users SET photo_url=@photoUrl, updated_at=NOW() WHERE uid=@uid',
        ),
        parameters: {'photoUrl': uploadResult['objectPath'], 'uid': userId},
      );
      final refreshedUser = await _userService.getUserByUid(userId);
      return Response.ok(
        jsonEncode({
          'success': true,
          'avatar_url': refreshedUser == null
              ? null
              : _avatarUrlForUser(request, refreshedUser),
          'size': uploadResult['size'],
          'contentType': uploadResult['contentType'],
        }),
        headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode({'error': e.message}),
        headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
      );
    } catch (e) {
      _logger.warning('Error uploading avatar: ${e.toString()}');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Upload failed: ${e.toString()}'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Get avatar - returns image bytes directly (proxy serve)
  Future<Response> getAvatar(Request request, String uid) async {
    try {
      if (_avatarService == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar service not configured'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }
      // Use the 'uid' argument provided by the router, NOT request.params
      final userId = uid;

      // Get user's photoUrl from database
      final user = await _userService.getUserByUid(userId);
      if (user == null || user.photoUrl == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar not found'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      // Check if object exists
      final exists = await _avatarService.objectExists(user.photoUrl!);
      if (!exists) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar file not found'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      // Fetch and serve image bytes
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
      _logger.warning('Error getting avatar: ${e.toString()}');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Upload failed: ${e.toString()}'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Delete avatar
  Future<Response> deleteAvatar(Request request, String uid) async {
    try {
      if (_avatarService == null) {
        return Response.notFound(
          jsonEncode({'error': 'Avatar service not configured'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      final userId = uid;

      // Get current photoUrl
      final user = await _userService.getUserByUid(userId);
      if (user == null || user.photoUrl == null) {
        return Response.notFound(
          jsonEncode({'error': 'No avatar to delete'}),
          headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
        );
      }

      // Delete from storage
      await _avatarService.deleteObject(user.photoUrl!);

      // Clear photoUrl in database
      final connection = await dbPool.getUserConnection();
      await connection.execute(
        Sql.named(
          'UPDATE users SET photo_url=@photoUrl, updated_at=NOW() WHERE uid=@uid',
        ),
        parameters: {'photoUrl': null, 'uid': userId},
      );
      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Avatar deleted',
          'avatar_url': null,
        }),
        headers: {HttpHeaders.contentTypeHeader: ContentType.json.toString()},
      );
    } catch (e) {
      _logger.warning('Error deleting avatar: ${e.toString()}');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Upload failed: ${e.toString()}'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // --- 4. ACCOUNT LIFECYCLE ---

  /// Deactivate user (Passed secure UID)
  Future<Response> deactivateUser(Request req, String uid) async {
    try {
      await _userService.deactivateUser(uid);
      return Response.ok(jsonEncode({'message': 'User deactivated'}));
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Reactivate user (Passed secure UID)
  Future<Response> reactivateUser(Request req, String uid) async {
    try {
      await _userService.reactivateUser(uid);
      return Response.ok(jsonEncode({'message': 'User reactivated'}));
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// Delete user (Passed secure UID)
  Future<Response> deleteUser(Request req, String uid) async {
    try {
      await _userService.deleteUser(uid);
      return Response.ok(jsonEncode({'message': 'User permanently deleted'}));
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // --- ADMIN / LIST ---
  /// Get all users (Admin only)
  Future<Response> getUsers(Request request) async {
    try {
      final users = await _userService.getUsers();
      return Response.ok(
        jsonEncode({'users': users}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal Server Error: $e'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// PUT /users/<uid>/role
  Future<Response> updateRole(Request req, String currentUid) async {
    try {
      // Check if a UID was provided in the URL (e.g., /users/W7CTh.../role)
      // If not provided (e.g., /me/role), use the currentUid from the token
      final targetUid = req.params['uid'] ?? currentUid;

      final body = jsonDecode(await req.readAsString());
      final newRole = body['role'] as String?;

      if (newRole == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Role field is required in request body'}),
        );
      }

      // Call the service to update Postgres and Firebase Custom Claims
      await _userService.updateUserRole(
        targetUid,
        newRole,
        currentUid,
        requesterTenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Role updated successfully for $targetUid',
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  ////////////////////////////////////////////////////////////////////////////////////////////////////////
  ///-------------------------------INVITE ENDPOINTS --------------------------------------------------////
  ////////////////////////////////////////////////////////////////////////////////////////////////////////

  /// POST /api/users/invite
  /// Invite a new user to the tenant
  Future<Response> inviteUser(Request req) async {
    try {
      final requesterUid = _getUidFromRequest(req);
      final body = jsonDecode(await req.readAsString());

      final email = (body['email'] ?? '').toString().trim();
      final rawRole = (body['role'] ?? 'viewer').toString();

      if (email.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // Validate role
      final normalizedRole = _normalizeInviteRole(rawRole);
      if (normalizedRole == null) {
        return Response.badRequest(
          body: jsonEncode({
            'error': 'Invalid role. Must be one of: admin, editor, viewer',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final invitedUser = await _userService.inviteUser(
        email: email,
        role: normalizedRole,
        inviterUid: requesterUid,
        tenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: invitedUser.toJson(),
            message: 'Invitation sent successfully to $email',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('Invite error: $e\n$st');
      return _errorResponse(e);
    }
  }

  /// GET /api/users/invite/validate?token=xyz
  /// Validate invite token (public endpoint - no auth required)
  Future<Response> validateInviteToken(Request req) async {
    try {
      final token = req.url.queryParameters['token'];

      if (token == null || token.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Token is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final pendingUser = await _userService.validateInviteToken(token);

      if (pendingUser == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid or expired invite token'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final tenantId = pendingUser.tenantId ?? pendingUser.organizationId;
      final tenant = tenantId == null
          ? null
          : await _userService.getTenantSummaryById(tenantId);

      // Return limited info (don't expose full user object)
      return Response.ok(
        jsonEncode(
          successResponse(
            data: {
              'email': pendingUser.email,
              'role': pendingUser.role,
              'tenant_id': tenantId,
              'tenant_name': tenant?['name'],
              'organization_name': tenant?['name'],
              'valid': true,
            },
            message: 'Valid invite token',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  // ===========================================================================
  // P0 FIX: Accept invite â€” IntelliToggle-style (frontend-first auth)
  // ===========================================================================
  //
  // BEFORE (broken):
  //   Frontend sends: { token, password, display_name }
  //   Backend calls createUserWithEmailAndPassword() â†’ INSUFFICIENT_PERMISSION
  //
  // AFTER (fixed â€” IntelliToggle pattern):
  //   Frontend validates token â†’ shows "Sign in with Google" or sign-up form
  //   User authenticates via Firebase CLIENT SDK (no admin privs needed)
  //   Frontend sends: { token, authenticated_uid, display_name }
  //   Backend links UID to pending user â†’ sets claims â†’ activates
  // ===========================================================================

  /// POST /api/users/invite/accept
  /// Accept invite and complete account setup
  ///
  /// Request body:
  /// ```json
  /// {
  ///   "token": "invite_token_from_email",
  ///   "authenticated_uid": "firebase_uid_from_frontend_auth",
  ///   "display_name": "John Doe",
  ///   "phone": "+1234567890"  // optional
  /// }
  /// ```
  ///
  /// Frontend flow:
  ///  1. GET /api/users/invite/validate?token=xxx  â†’ confirms token is valid
  ///  2. User signs in with Google (or creates email/password account)
  ///     via Firebase CLIENT SDK â€” this creates the Firebase user
  ///  3. POST /api/users/invite/accept with the token + Firebase UID
  ///  4. Backend links UID, sets custom claims, activates account
  Future<Response> acceptInvite(Request req) async {
    try {
      final body = jsonDecode(await req.readAsString());

      final token = (body['token'] ?? '').toString().trim();
      final authenticatedUid = (body['authenticated_uid'] ?? '')
          .toString()
          .trim();
      final displayName = (body['display_name'] ?? '').toString().trim();
      final phone = body['phone']?.toString().trim();

      // Validate required fields
      if (token.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invite token is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (authenticatedUid.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({
            'error':
                'authenticated_uid is required. '
                'The user must sign in via Firebase on the frontend first, '
                'then pass the resulting Firebase UID here.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (displayName.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Display name is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _userService.acceptInvite(
        inviteToken: token,
        authenticatedUid: authenticatedUid,
        displayName: displayName,
        phone: phone,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result,
            message: 'Account activated successfully. You are now signed in.',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('Accept invite error: $e\n$st');
      return _errorResponse(e);
    }
  }

  /// POST /api/users/invite/resend
  /// Resend invite email
  Future<Response> resendInvite(Request req) async {
    try {
      final requesterUid = _getUidFromRequest(req);
      final body = jsonDecode(await req.readAsString());

      final email = (body['email'] ?? '').toString().trim();

      if (email.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      await _userService.resendInvite(
        email,
        requesterUid,
        requesterTenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: {'email': email},
            message: 'Invitation resent successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  /// DELETE /api/users/invite
  /// Revoke/cancel a pending invite
  Future<Response> revokeInvite(Request req) async {
    try {
      final requesterUid = _getUidFromRequest(req);
      final body = jsonDecode(await req.readAsString());

      final email = (body['email'] ?? '').toString().trim();

      if (email.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Email is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      await _userService.revokeInvite(
        email,
        requesterUid,
        requesterTenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: {'email': email},
            message: 'Invitation revoked successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  /// GET /api/users/invites/pending
  /// Get all pending invites for the tenant
  Future<Response> getPendingInvites(Request req) async {
    try {
      final requesterTenantId = _getActiveTenantIdFromRequest(req);
      if (requesterTenantId == null) {
        return Response.forbidden(
          jsonEncode({'error': 'User has no tenant'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final pendingInvites = await _userService.getPendingInvites(
        requesterTenantId,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: pendingInvites.map((user) => user.toJson()).toList(),
            message: 'Pending invites retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  ////////////////////////////////////////////////////////////////////////////////////////////////////////
  ///-------------------------------TEAM MANAGEMENT ---------------------------------------------------////
  ////////////////////////////////////////////////////////////////////////////////////////////////////////

  /// GET /api/users/team
  /// Get all team members in the tenant
  Future<Response> getTeamMembers(Request req) async {
    try {
      final requesterTenantId = _getActiveTenantIdFromRequest(req);
      if (requesterTenantId == null) {
        return Response.forbidden(
          jsonEncode({'error': 'User has no tenant'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final teamMembers = await _userService.getTeamMembersByTenant(
        requesterTenantId,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: teamMembers.map((user) => user.toJson()).toList(),
            message: 'Team members retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  /// DELETE /api/v1/users/{uid}
  /// Remove an active member from the requester's organization
  Future<Response> removeUserFromOrganization(
    Request req,
    String targetUid,
  ) async {
    try {
      final requesterUid = _getUidFromRequest(req);

      await _userService.removeUserFromTenant(
        targetUid: targetUid,
        requesterUid: requesterUid,
        requesterTenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: {'uid': targetUid, 'success': true},
            message: 'User removed from organization successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  /// PUT /api/v1/users/{uid}/role
  /// Update user role (owner/admin only)
  Future<Response> updateUserRole(Request req, String targetUid) async {
    try {
      final requesterUid = _getUidFromRequest(req);
      final body = jsonDecode(await req.readAsString());

      final newRole = (body['role'] ?? '').toString().trim();

      if (newRole.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Role is required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      await _userService.updateUserRole(
        targetUid,
        newRole,
        requesterUid,
        requesterTenantId: _getActiveTenantIdFromRequest(req),
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: {'uid': targetUid, 'new_role': newRole},
            message: 'User role updated successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  /// GET /api/users/roles
  /// Get available roles with descriptions
  Future<Response> getAvailableRoles(Request req) async {
    try {
      final roles = _userService.getAvailableRoles();

      return Response.ok(
        jsonEncode(
          successResponse(
            data: roles,
            message: 'Available roles retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Response _errorResponse(Object e) {
    print('âŒ Users controller error: $e');

    // Determine appropriate status code
    final statusCode = e.toString().contains('Unauthorized')
        ? 403
        : e.toString().contains('not found')
        ? 404
        : 400;

    return Response(
      statusCode,
      body: jsonEncode({'error': e.toString()}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
