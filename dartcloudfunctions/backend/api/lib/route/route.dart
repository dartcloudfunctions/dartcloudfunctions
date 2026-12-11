import 'package:dartcloudfunctions_api/config/app_config.dart'; // 👈 Added
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/function/dart_runtime_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_controller.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_jwt.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_service.dart';
import 'package:dartcloudfunctions_api/modules/deploy/deploy_api.dart';
import 'package:dartcloudfunctions_api/route/admin_auth_route.dart';
import 'package:dartcloudfunctions_api/route/admin_routes.dart';
import 'package:dartcloudfunctions_api/route/auth_routes.dart';
import 'package:dartcloudfunctions_api/route/enterprise_routes.dart';
import 'package:dartcloudfunctions_api/route/export_router.dart';
import 'package:dartcloudfunctions_api/route/function_routes.dart';
import 'package:dartcloudfunctions_api/route/health_routes.dart';
import 'package:dartcloudfunctions_api/route/integration_routes.dart';
import 'package:dartcloudfunctions_api/route/ip_security_router.dart';
import 'package:dartcloudfunctions_api/route/notification_router.dart';
import 'package:dartcloudfunctions_api/route/pricing_routes.dart';
import 'package:dartcloudfunctions_api/route/product_route.dart';
import 'package:dartcloudfunctions_api/route/project_routes.dart';
import 'package:dartcloudfunctions_api/route/public_metadata_routes.dart';
import 'package:dartcloudfunctions_api/route/sandbox_routes.dart';
import 'package:dartcloudfunctions_api/route/users_route.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_infra/persistence/dart_runtime_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';
import 'package:ds_shelf/ds_shelf.dart';

/// Admin-specific routes for admin.dartcloudfunction.com
class AdminApiRoutes {
  final PostgresPool dbPool;
  final AppConfiguration config;

  AdminApiRoutes(this.dbPool, this.config);

  Future<Router> get router async {
    final router = Router();

    router.mount('/', PublicMetadataRoutes().router);

    // Health check
    final healthRoutes = HealthRoutes();
    router.mount('/', healthRoutes.router);

    // Admin Authentication
    final adminAuthRoutes = await AdminAuthRoutes.create(dbPool, config);
    router.mount('/auth', adminAuthRoutes.router);
    // GET  admin.dartcloudfunction.com/auth/sso
    // POST admin.dartcloudfunction.com/auth/email-password

    // Admin Dashboard
    final adminRoutes = await AdminRoutes.create(dbPool, config);
    router.mount('/api/v1/admin', adminRoutes.router);
    // GET admin.dartcloudfunction.com/dashboard/users
    // GET admin.dartcloudfunction.com/dashboard/stats
    // GET admin.dartcloudfunction.com/dashboard/functions

    // Shared authenticated settings routes used by the admin navbar.
    // These are still protected by the outer Firebase auth middleware because
    // /api/setting/notification is not part of the admin auth bypass list.
    final notificationRoutes = NotificationRouter.create(dbPool, config);
    router.mount('/api/setting/notification', notificationRoutes.router);

    router.all('/<ignored|.*>', (Request _) => Response.notFound('404'));
    return router;
  }
}

typedef BillingHandlers = ({Handler api, Handler webhooks});
typedef LoadBilling =
    Future<BillingHandlers> Function(PostgresPool, AppConfiguration);

void mountBillingRoutes(Router router, BillingHandlers? billing) {
  Response unavailable(Request request) => Response(
    503,
    body: '{"error":"BILLING_INTEGRATION_UNAVAILABLE"}',
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );
  router.mount('/api/v1/billing', billing?.api ?? unavailable);
  router.mount('/webhooks', billing?.webhooks ?? unavailable);
  router.mount('/v1/webhooks', billing?.webhooks ?? unavailable);
}

/// User-specific routes for api.dartcloudfunction.com
class UserApiRoutes {
  final PostgresPool dbPool;
  final AppConfiguration config;

  final LoadBilling? loadBilling;

  UserApiRoutes(this.dbPool, this.config, {this.loadBilling});

  Future<Router> get router async {
    final router = Router();

    router.mount('/', PublicMetadataRoutes().router);
    final runtimeRepository = DartRuntimeRepositoryImpl(dbPool);
    final runtimeService = RuntimeVersionService(runtimeRepository);
    final notificationRepository = PostgresNotificationRepository(dbPool);
    final notificationService = NotificationService(
      notificationRepository,
      projectId: config.firebaseProjectId,
      serviceAccountEmail: config.workloadIdentityServiceAccountEmail,
      emailService: BrevoEmailService(
        apiKey: config.enterpriseSubmissionApiKey,
      ),
    );

    // 🚀 DEPLOYMENT API - NEW!
    final deployApi = DeployApi(
      pool: dbPool,
      config: config,
      runtimeVersionService: runtimeService,
      scriptPath: './functions/deploy.sh',
      notificationService: notificationService,
    );
    router.mount('/api/v1', deployApi.router);
    // POST api.dartcloudfunction.com/api/v1/projects/<projectId>/deployments
    // GET  api.dartcloudfunction.com/api/v1/projects/<projectId>/deployments/<deploymentId>
    // GET  api.dartcloudfunction.com/api/v1/projects/<projectId>/deployments/<deploymentId>/events
    // GET  api.dartcloudfunction.com/api/v1/deploy/status

    // Health check
    final healthRoutes = HealthRoutes();
    router.mount('/', healthRoutes.router);

    // User Authentication
    final authRoutes = AuthRoutes.create(dbPool, config);
    router.mount('/api/v1/auth', authRoutes.router);
    // POST /api/v1/auth/login
    // POST /api/v1/auth/register

    final oauth2Controller = OAuth2Controller(
      OAuth2Service(
        store: PostgresOAuth2ClientStore(dbPool),
        jwtCodec: OAuth2JwtCodec(
          secret: config.oauth2JwtSecret,
          issuer: config.publicApiBaseUrl,
        ),
        environment: config.environment,
      ),
    );
    router.mount('/api/v1/oauth2', oauth2Controller.router);
    // POST /api/v1/oauth2/token
    // GET/POST/PATCH/DELETE /api/v1/oauth2/clients

    // User Management
    final userRoutes = await UserRoutes.create(dbPool, config);
    router.mount('/api/v1', userRoutes.router);
    // GET /api/v1/users/profile

    // Functions
    final functionRoutes = FunctionRoutes.create(dbPool, config);
    router.mount('/api/v1/functions', functionRoutes.router);
    // GET api.dartcloudfunction.com/api/v1/functions
    // POST api.dartcloudfunction.com/api/v1/functions

    final runtimeController = DartRuntimeController(runtimeService);
    router.get('/api/v1/runtime-versions', runtimeController.getCatalog);
    router.get('/api/v1/runtimes', runtimeController.getCatalog);

    // Projects
    final projectRoutes = await ProjectRoutes.create(dbPool, config);
    router.mount('/api/v1', projectRoutes.router);
    // GET api.dartcloudfunction.com/api/v1/projects

    // Sandbox
    final sandboxRoutes = await SandboxRoutes.create(dbPool, config);
    router.mount('/api/internal/sandbox', sandboxRoutes.router);

    // Settings
    final notificationRoutes = NotificationRouter.create(dbPool, config);
    router.mount('/api/setting/notification', notificationRoutes.router);

    final ipRestrictionRoutes = IpSecurityRouter.create(dbPool, config);
    router.mount('/api/setting/', ipRestrictionRoutes.router);

    // Billing
    final pricingRoutes = PricingRoutes.create(dbPool);
    router.mount('/api/v1/pricing-tiers', pricingRoutes.router);

    mountBillingRoutes(router, await loadBilling?.call(dbPool, config));

    // Integrations
    final integrationRoutes = await IntegrationRoutes.create(dbPool, config);
    router.mount('/api/v1', integrationRoutes.router);

    final enterpriseRoutes = await EnterpriseFormRoutes.create(dbPool, config);
    router.mount('/api/v1/enterprise', enterpriseRoutes.router);

    final exportRoutes = ExportRouter(dbPool, config);
    router.mount('/api/v1/export', exportRoutes.router);
    // 👇 Product Tour Integration
    // We instantiate it here. It handles its own controller/service creation.
    final productTourRoutes = ProductTourRouter(dbPool);

    router.mount('/api/v1', productTourRoutes.handler);

    // GET /api/v1/users/<userId>/tours/<tourKey>
    router.all('/<ignored|.*>', (Request _) => Response.notFound('404'));
    return router;
  }
}
