import 'dart:convert';
import 'package:dartcloudfunctions_api/config/app_config.dart'; // 👈 Added
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart'; // 👈 Added
import 'package:dartcloudfunctions_core/entities/ip_security_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_infra/persistence/ip_security_repository_impl.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

class IpSecurityRouter {
  final PostgresPool dbPool;
  final AppConfiguration config; //
  late final IpSecurityRepository _repository;

  // 1. Dependency Injection
  IpSecurityRouter(this.dbPool, this.config) {
    _repository = PostgresIpSecurityRepository(dbPool);
  }

  // 2. Factory Pattern
  static IpSecurityRouter create(PostgresPool pool, AppConfiguration config) {
    return IpSecurityRouter(pool, config);
  }

  Router get router {
    final router = Router();

    // Define routes on an inner router
    final innerRouter = Router();
    innerRouter.get('/ip-restrictions', _handleGetSettings);
    innerRouter.put('/ip-restrictions', _handleUpdateSettings);

    // 3. Apply Auth Middleware
    // This populates request.context['user']
    final protected = Pipeline()
        .addMiddleware(authenticateFirebaseToken(dbPool, config))
        .addHandler(innerRouter);

    router.mount('/', protected);

    return router;
  }

  // --- Handlers ---

  Future<Response> _handleGetSettings(Request request) async {
    try {
      final userContext = request.context['user'] as Map<String, dynamic>?;
      final tenantId = userContext?['tenant_id'] as String?;

      if (tenantId == null || tenantId.isEmpty) {
        return Response.forbidden(
          jsonEncode({'error': 'Unauthorized: No Tenant ID found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final settings = await _repository.getSettings(tenantId);

      return Response.ok(
        jsonEncode(settings.toJson()),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      print('Error fetching IP settings: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to load settings'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> _handleUpdateSettings(Request request) async {
    try {
      final userContext = request.context['user'] as Map<String, dynamic>?;
      final tenantId = userContext?['tenant_id'] as String?;

      if (tenantId == null || tenantId.isEmpty) {
        return Response.forbidden(
          jsonEncode({'error': 'Unauthorized: No Tenant ID found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final payload = await request.readAsString();
      if (payload.isEmpty) {
        return Response.badRequest(body: 'Missing body');
      }

      final json = jsonDecode(payload);
      final settings = IpSecuritySettings.fromJson(json);

      // Validate: If mode is ALLOW_LISTED, ensure at least one IP is provided
      if (settings.mode == IpMode.allowListed && settings.allowedIps.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({
            'error':
                'At least one IP is required when Allow Listed mode is active.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      await _repository.updateSettings(tenantId, settings);

      return Response.ok(
        jsonEncode({'message': 'IP restrictions updated successfully'}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      print('Error updating IP settings: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Update failed', 'details': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
