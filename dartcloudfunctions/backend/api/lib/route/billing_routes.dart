import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/modules/billing/billing_controller.dart';
import 'package:dartcloudfunctions_api/modules/billing/billing_service.dart';
import 'package:dartcloudfunctions_api/modules/billing/subscription_lifecycle_service.dart';
import 'package:dartcloudfunctions_api/middleware/tenant_middleware.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/project_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/tenant_repository_impl.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';

class BillingRoutes {
  final BillingController billingController;
  final TenantRepositoryImpl tenantRepository;
  final PostgresPool pool;
  final AppConfiguration config;

  BillingRoutes(
    this.billingController,
    this.tenantRepository,
    this.pool,
    this.config,
  );

  static Future<BillingRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    final tenantRepository = TenantRepositoryImpl.withPool(pool);
    final lifecycleService = BillingLifecycleService(
      projectRepository: ProjectRepositoryImpl(pool),
      functionRepository: FunctionRepositoryImpl(pool),
    );
    final billingService = BillingService(
      config,
      tenantRepository,
      pool,
      lifecycleService,
    );
    final billingController = BillingController(billingService);

    return BillingRoutes(billingController, tenantRepository, pool, config);
  }

  Router get router {
    final router = Router();

    final protected = Pipeline()
        .addMiddleware(authenticateFirebaseToken(pool, config))
        .addMiddleware(tenantMiddleware(tenantRepository))
        .addHandler(
          Router()
            ..post('/checkout', billingController.createCheckout)
            ..post('/portal', billingController.createPortal)
            ..get('/subscription', billingController.getSubscription)
            ..get('/downgrade-preview', billingController.getDowngradePreview)
            ..post('/downgrade', billingController.enforceDowngrade),
        );

    router.mount('/', protected);

    return router;
  }

  /// Webhooks are public (verified by signature)
  Router get webhookRouter {
    final router = Router();
    router.post('/stripe', billingController.handleWebhook);
    return router;
  }
}
