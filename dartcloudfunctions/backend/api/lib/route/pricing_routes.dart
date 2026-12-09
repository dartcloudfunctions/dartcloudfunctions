import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/modules/pricing_tier/pricing_tier_controller.dart';
import 'package:dartcloudfunctions_api/modules/pricing_tier/pricing_tier_service.dart';
import 'package:dartcloudfunctions_infra/persistence/pricing_tier_repository_impl.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
// import 'package:dartcloudfunctions_api/config/app_config.dart'; // Not needed if passed in or not used

class PricingRoutes {
  final PricingController pricingController;

  PricingRoutes(this.pricingController);

  // ✅ Fix: Accept the EXISTING pool
  // No need for 'Future' anymore since we aren't awaiting anything
  static PricingRoutes create(PostgresPool pool) {
    final repository = PricingRepository(pool);
    final service = PricingService(repository);
    final pricingController = PricingController(service);

    return PricingRoutes(pricingController);
  }

  Router get router {
    final router = Router();

    // Public endpoint - pricing tiers are typically public
    router.get('/', pricingController.getPricingTiers);

    return router;
  }
}
