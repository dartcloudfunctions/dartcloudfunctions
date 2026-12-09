/// Admin Routes for DartCloudFunctions
/// Includes dashboard/admin management routes.
/// Location: api/lib/route/admin_routes.dart
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/middleware/admin_auth_middleware.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_controller.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/intellitoggle_admin_client.dart';
import 'package:dartcloudfunctions_api/modules/admin/admin_dashboard_controller.dart';
import 'package:dartcloudfunctions_api/modules/admin/admin_dashboard_service.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_controller.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_invitation_controller.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_invitation_service.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_service.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

import 'package:googleapis/storage/v1.dart' as storage_api;
import 'package:googleapis_auth/auth_io.dart' as auth;

class AdminRoutes {
  final DashboardController dashboardController;
  final AdminController adminController;
  final AdminInvitationController adminInvitationController;
  final AdminFeatureFlagController featureFlagController;
  final PostgresPool pool;
  final AppConfiguration config;

  AdminRoutes(
    this.dashboardController,
    this.adminController,
    this.adminInvitationController,
    this.featureFlagController,
    this.pool,
    this.config,
  );

  static Future<AdminRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    // 1. Initialize AvatarService
    final avatarService = AvatarService(
      bucketName: config.avatarBucketName,
      authClientFactory: () async {
        return await auth.clientViaApplicationDefaultCredentials(
          scopes: [storage_api.StorageApi.devstorageReadWriteScope],
        );
      },
    );

    // 2. Initialize Dashboard
    final dashboardService = DashboardService(pool, avatarService);
    final dashboardController = DashboardController(
      dashboardService,
      avatarService,
      pool,
    );

    // 3. Initialize Admin Auth
    final appDb = await pool.getAppConnection();
    final adminService = AdminService(appDb);
    final adminController = AdminController(adminService);
    final adminInvitationController = AdminInvitationController(
      AdminInvitationService(
        pool,
        config,
        BrevoEmailService(apiKey: config.enterpriseSubmissionApiKey),
      ),
    );
    final featureFlagController = AdminFeatureFlagController(
      AdminFeatureFlagService(IntelliToggleAdminClient(config: config)),
    );

    return AdminRoutes(
      dashboardController,
      adminController,
      adminInvitationController,
      featureFlagController,
      pool,
      config,
    );
  }

  Router get router {
    final router = Router();

    final protected = Pipeline()
        .addMiddleware(authenticateAdminToken(pool, config))
        .addHandler(
          Router()
            // ================================================================
            // 1. APP USERS (Standard Users Table)
            // ================================================================
            ..get('/users', dashboardController.listUsers)
            ..get('/users/<id>', dashboardController.getUser)
            ..patch('/users/<id>/status', dashboardController.updateUserStatus)
            ..patch('/users/<id>/role', dashboardController.updateUserRole)
            // ================================================================
            // 2. SYSTEM ADMINS (Admin Users Table)
            // ================================================================
            ..get('/admins', adminController.listAdmins)
            ..get('/admins/profile', adminController.getAdminProfile)
            ..get(
              '/admins/<userId>/role',
              dashboardController.getSystemAdminRole,
            )
            ..patch('/admins/<userId>/role', adminController.updateAdminRole)
            ..patch(
              '/admins/<userId>/deactivate',
              adminController.deactivateAdmin,
            )
            ..patch('/admins/<userId>/activate', adminController.activateAdmin)
            ..get('/invitations', adminInvitationController.listInvitations)
            ..post('/invitations', adminInvitationController.createInvitation)
            ..post(
              '/invitations/resend',
              adminInvitationController.resendInvitation,
            )
            ..delete('/invitations', adminInvitationController.revokeInvitation)
            // ================================================================
            // 3. STATS
            // ================================================================
            ..get('/dashboard/stats', dashboardController.getDashboardStats)
            ..get('/stats/admins', adminController.getAdminStats)
            ..get('/stats/sessions', adminController.getSessionStats)
            ..get('/sessions/active', adminController.getActiveSessions)
            // ================================================================
            // 4. FUNCTIONS
            // ================================================================
            ..get('/functions', dashboardController.listFunctions)
            ..get('/functions/<id>', dashboardController.getFunction)
            // ================================================================
            // 5. FEATURE FLAGS
            // ================================================================
            ..get('/feature-flags', featureFlagController.listFlags)
            ..post(
              '/feature-flags/bootstrap',
              featureFlagController.bootstrapFlags,
            )
            ..get('/feature-flags/<flagKey>', featureFlagController.getFlag)
            ..patch(
              '/feature-flags/<flagKey>',
              featureFlagController.updateFlag,
            )
            ..post(
              '/feature-flags/<flagKey>/evaluate',
              featureFlagController.evaluateFlag,
            )
            // ================================================================
            // 6. SETTINGS (Current Admin Profile)
            // ================================================================
            ..get('/settings/<userId>', dashboardController.getUserSettings)
            ..patch(
              '/settings/<userId>/general',
              dashboardController.updateGeneralSettings,
            )
            ..post(
              '/settings/<userId>/avatar',
              dashboardController.uploadAvatar,
            )
            ..get('/settings/<userId>/avatar', dashboardController.getAvatar)
            ..delete(
              '/settings/<userId>/avatar',
              dashboardController.deleteAvatar,
            )
            ..patch(
              '/settings/<userId>/preferences',
              dashboardController.updatePreferences,
            )
            // ================================================================
            // 7. LOGOUT
            // ================================================================
            ..post('/logout', adminController.logout),
        );

    router.mount('/', protected);

    return router;
  }
}
