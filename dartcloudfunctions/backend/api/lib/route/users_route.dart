/// User Routes for DartCloudFunctions
/// Location: api/lib/route/users_route.dart
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/users/users_controller.dart';
import 'package:dartcloudfunctions_api/modules/users/users_service.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:ds_shelf/ds_shelf.dart';

import 'package:googleapis/storage/v1.dart' as storage_api;
import 'package:googleapis_auth/auth_io.dart' as auth;

const String managedUserRoleRoutePath = '/users/<uid>/role';

void registerManagedUserRoleRoute(
  Router router,
  Future<Response> Function(Request req, String targetUid) handler,
) {
  router.put(
    managedUserRoleRoutePath,
    (Request req, String targetUid) => handler(req, targetUid),
  );
}

class UserRoutes {
  final UserController userController;
  final PostgresPool pool;
  final AppConfiguration config;

  UserRoutes(this.userController, this.pool, this.config);

  static Future<UserRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    final firebaseAuth = FirebaseApp.instance.getAuth();

    // 1. Initialize Notification Infrastructure
    final notifRepo = PostgresNotificationRepository(pool);
    final brevoEmailService = BrevoEmailService(
      apiKey: config.enterpriseSubmissionApiKey,
    );
    final notificationService = NotificationService(
      notifRepo,
      projectId: config.firebaseProjectId,
      serviceAccountEmail: config.workloadIdentityServiceAccountEmail,
      emailService: brevoEmailService,
    );

    // 2. Initialize AvatarService with authClientFactory
    final avatarService = AvatarService(
      bucketName: config.avatarBucketName,
      authClientFactory: () async {
        return await auth.clientViaApplicationDefaultCredentials(
          scopes: [storage_api.StorageApi.devstorageReadWriteScope],
        );
      },
    );
    // 3. Initialize Services
    final userService = UserService(
      avatarService,
      firebaseAuth,
      pool,
      brevoEmailService,
      config,
    );

    // 4. Create Controller
    final userController = UserController(
      userService,
      notificationService,
      avatarService,
      pool,
    );

    return UserRoutes(userController, pool, config);
  }

  // Auth is already applied by the server-level _conditionalAuthMiddleware
  // in server.dart for all non-public paths. Adding it here would double the
  // Firebase token verification and ensureUserTenant DB round-trips.
  //
  // Public endpoints (invite/validate, invite/accept) are listed in
  // server.dart's publicPaths so the server middleware skips them.
  Router get router {
    final router = Router();

    // Helper: extract UID from the user context set by server-level auth.
    String getUid(Request req) {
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

    // Adapter: inject the current user's UID into the handler signature.
    Handler withCurrentUid(
      Future<Response> Function(Request req, String uid) handler,
    ) {
      return (Request req) => handler(req, getUid(req));
    }

    // ========== PROFILE MANAGEMENT ==========
    router.get('/me', withCurrentUid(userController.getUserByUid));
    router.put('/me', withCurrentUid(userController.updateUserProfile));
    router.get(
      '/me/tenant',
      withCurrentUid(userController.getTenantForUser),
    );
    router.get(
      '/me/tenants',
      withCurrentUid(userController.getTenantMemberships),
    );
    // Backward-compatible alias.
    router.get(
      '/me/organization',
      withCurrentUid(userController.getTenantForUser),
    );

    // ========== SECURITY ==========
    router.put(
      '/me/password',
      withCurrentUid(userController.changePassword),
    );

    // ========== DEVICES ==========
    router.get(
      '/me/devices',
      withCurrentUid(userController.getConnectedDevices),
    );
    router.delete(
      '/me/devices/<deviceId>',
      withCurrentUid(userController.revokeDevice),
    );

    // ========== AVATAR ==========
    router.post(
      '/me/avatar',
      withCurrentUid(userController.uploadAvatar),
    );
    router.get('/me/avatar', withCurrentUid(userController.getAvatar));
    router.delete(
      '/me/avatar',
      withCurrentUid(userController.deleteAvatar),
    );

    // ========== LIFECYCLE ==========
    router.post(
      '/me/deactivate',
      withCurrentUid(userController.deactivateUser),
    );
    router.post(
      '/me/reactivate',
      withCurrentUid(userController.reactivateUser),
    );
    router.delete('/me', withCurrentUid(userController.deleteUser));

    // ========== ROLE MANAGEMENT ==========
    router.put('/me/role', withCurrentUid(userController.updateRole));

    // ========== ADMIN ==========
    router.get('/users', userController.getUsers);
    router.get('/roles', userController.getAvailableRoles);

    // ========== INVITE MANAGEMENT ==========
    // Invite a new user (admin/owner only)
    router.post('/invite', userController.inviteUser);

    // Validate invite token (public — bypasses server-level auth via publicPaths)
    router.get('/invite/validate', userController.validateInviteToken);

    // Accept invite and create account (public — bypasses server-level auth)
    router.post('/invite/accept', userController.acceptInvite);

    // Resend invite
    router.post('/invite/resend', userController.resendInvite);

    // Revoke invite
    router.delete('/invite', userController.revokeInvite);

    // Get pending invites
    router.get('/invites/pending', userController.getPendingInvites);

    // ========== TEAM MANAGEMENT ==========
    router.get('/team/members', userController.getTeamMembers);

    // Remove an active team member from the organization
    router.delete('/users/<uid>', (Request req, String targetUid) {
      return userController.removeUserFromOrganization(req, targetUid);
    });

    // Update user role (owner/admin only)
    registerManagedUserRoleRoute(router, userController.updateUserRole);

    return router;
  }
}
