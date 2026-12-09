import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/sandbox/sandbox_controller.dart';
import 'package:dartcloudfunctions_api/modules/sandbox/sandbox_service.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

// Module Imports

import 'package:dartcloudfunctions_core/services/sandbox_cleanup_service.dart';
import 'package:dartcloudfunctions_infra/persistence/sand_box_repositiry_impl.dart'; // SandboxSeeder
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';

// Infrastructure / Repositories
import 'package:dartcloudfunctions_infra/persistence/tenant_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/project_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';

class SandboxRoutes {
  final SandboxController controller;

  SandboxRoutes(this.controller);

  /// Factory method to initialize all dependencies and return the Routes instance.
  /// This acts as the "Composition Root" for the Sandbox module.
  static Future<SandboxRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    // 1. Initialize Repositories (Infrastructure Layer)
    // Using the shared PostgresPool passed from the main application
    final functionRepo = FunctionRepositoryImpl(pool);
    final projectRepo = ProjectRepositoryImpl(pool);
    final tenantRepo = TenantRepositoryImpl.withPool(pool);

    // 2. Initialize Seeder
    // Handles creating the demo projects and functions
    final seeder = SandboxSeeder(
      projectRepo: projectRepo,
      functionRepo: functionRepo,
    );

    final notificationRepository = PostgresNotificationRepository(pool);
    final notificationService = NotificationService(
      notificationRepository,
      projectId: config.firebaseProjectId,
      serviceAccountEmail: config.workloadIdentityServiceAccountEmail,
      emailService: BrevoEmailService(
        apiKey: config.enterpriseSubmissionApiKey,
      ),
    );

    // 3. Initialize Cleanup Service
    // Handles deleting expired sandboxes
    final cleanup = SandboxCleanupService(
      tenantRepo,
      notificationService: notificationService,
    );

    // ⚠️ Start the automated cleanup timer (runs every 12h by default)
    cleanup.start();

    // 4. Initialize Sandbox Service
    // Handles the core business logic
    final service = SandboxService(tenantRepo, seeder);

    // 5. Initialize Controller
    // The controller requires Service, Cleanup, and TenantRepo
    final controller = SandboxController(service, cleanup, tenantRepo, pool);

    return SandboxRoutes(controller);
  }

  /// Define the Router and map endpoints to Controller methods
  Router get router {
    final router = Router();

    // --- Sandbox Lifecycle ---

    // POST /sandbox/subscribe
    // Activates sandbox mode for the current user
    router.post('/subscribe', controller.createSubscription);

    // POST /sandbox/reset
    // Wipes data and re-seeds the environment
    router.post('/reset', controller.resetData);

    // GET /sandbox/status
    // Returns expiration details and limits
    router.get('/status', controller.getSandboxStatus);

    // --- Maintenance (Admin) ---

    router.post('/sandbox/cleanup/force', controller.forceCleanup);

    // Check cleanup status (see all sandboxes and expiration)
    router.get('/sandbox/cleanup/status', controller.checkCleanupStatus);

    // Dry run (see what would be deleted without deleting)
    router.post('/sandbox/cleanup/dry-run', controller.dryRunCleanup);

    // Test expire (manually expire a sandbox for testing)
    router.post(
      '/sandbox/cleanup/test-expire/<tenantId>',
      controller.testExpireSandbox,
    );
    return router;
  }
}
