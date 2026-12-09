import 'package:ds_shelf/ds_shelf.dart';

class HealthRoutes {
  Router get router {
    final router = Router();
    router.get('/health', (Request _) => Response.ok('OK'));
    return router;
  }
}
