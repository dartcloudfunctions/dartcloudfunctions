import 'package:dartcloudfunctions_api/modules/product_tour/product_tour_controller.dart';
import 'package:dartcloudfunctions_api/modules/product_tour/product_tour_service.dart';
import 'package:dartcloudfunctions_infra/persistence/product_tour_repository.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';

class ProductTourRouter {
  late final ProductTourController _controller;

  ProductTourRouter(PostgresPool dbPool) {
    final repository = ProductTourRepository(dbPool);
    final service = ProductTourService(repository);
    _controller = ProductTourController(service);
  }

  Handler get handler {
    final router = Router();

    // GET: Check if done
    router.get('/users/<userId>/tour-status', _controller.getStatus);

    // PUT: Mark as done
    router.put('/users/<userId>/tour-status', _controller.updateStatus);

    // DELETE: Reset (Delete the record)
    router.delete('/users/<userId>/tour-status', _controller.deleteStatus);

    return router.call;
  }
}
