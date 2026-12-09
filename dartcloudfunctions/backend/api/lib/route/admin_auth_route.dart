import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/admin_auth/admin_auth_service.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:ds_shelf/ds_shelf.dart';

class AdminAuthRoutes {
  final AdminAuthController controller;
  final PostgresPool pool;
  final AppConfiguration config;

  AdminAuthRoutes(this.controller, this.pool, this.config);

  static Future<AdminAuthRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    final appDb = await pool.getAppConnection();
    final userDb = await pool.getUserConnection();
    final auth = FirebaseApp.instance.getAuth();

    final controller = AdminAuthController(appDb, userDb, auth);

    return AdminAuthRoutes(controller, pool, config);
  }

  Router get router {
    final router = Router();

    // Public routes (no admin invitation endpoints).
    router.post('/sso', controller.ssoSignIn);
    router.post('/email-password', controller.emailPasswordSignIn);
    router.post('/passwordless/send', controller.sendPasswordlessLink);
    router.post('/passwordless/verify', controller.verifyPasswordlessLink);

    return router;
  }
}
