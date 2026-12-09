import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:dartcloudfunctions_api/modules/auth/auth_controller.dart';
import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

class AuthRoutes {
  final AuthController authController;
  final PostgresPool pool;
  final AppConfiguration config;

  AuthRoutes(this.authController, this.pool, this.config);

  static AuthRoutes create(PostgresPool pool, AppConfiguration config) {
    final authService = AuthService(Future.value(config), pool);
    final authController = AuthController(authService);

    return AuthRoutes(authController, pool, config);
  }

  Router get router {
    final router = Router()
      ..post('/signup', authController.signUp)
      ..post('/login', authController.login)
      ..post('/signin/google', authController.googleSignIn)
      ..post('/signin/microsoft', authController.microsoftSignIn)
      ..post('/signin/github', authController.githubSignIn)
      ..post('/forgot-password', authController.forgotPassword);

    final logoutHandler = Pipeline()
        .addMiddleware(authenticateFirebaseToken(pool, config))
        .addHandler(authController.logout);
    router.post('/logout', logoutHandler);

    return router;
  }
}
