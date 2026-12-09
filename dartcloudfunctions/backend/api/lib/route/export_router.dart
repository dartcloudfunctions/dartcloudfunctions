import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/export_settings.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_infra/persistence/export_repository_impl.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart'; // 👈 Added
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart'; // 👈 Added

class ExportRouter {
  final PostgresPool dbPool;
  final AppConfiguration config; // 👈 Store config
  late final ExportRepository _repository;

  // 1. Dependency Injection
  ExportRouter(this.dbPool, this.config) {
    _repository = PostgresExportRepository(dbPool);
  }

  // 2. Factory Pattern (Optional, but keeps consistency)
  static ExportRouter create(PostgresPool pool, AppConfiguration config) {
    return ExportRouter(pool, config);
  }

  Router get router {
    final router = Router();

    // Define actual routes on an inner router
    final innerRouter = Router();
    innerRouter.post('/trigger', _handleExportRequest);

    // 3. Apply Auth Middleware
    // This ensures request.context['user'] is populated!
    final protected = Pipeline()
        .addMiddleware(authenticateFirebaseToken(dbPool, config))
        .addHandler(innerRouter);

    router.mount('/', protected);

    return router;
  }

  Future<Response> _handleExportRequest(Request request) async {
    try {
      // 1. GET TENANT ID FROM CONTEXT
      final userContext = request.context['user'] as Map<String, dynamic>?;
      final tenantId = userContext?['tenant_id'] as String?;

      if (tenantId == null || tenantId.isEmpty) {
        return Response.forbidden(
          jsonEncode({
            'error': 'Unauthorized: No Tenant ID found for this user.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // 2. Parse Payload
      final payload = await request.readAsString();
      if (payload.isEmpty) {
        return Response.badRequest(body: 'Request body is empty');
      }

      final Map<String, dynamic> json = jsonDecode(payload);
      final settings = ExportSettings.fromJson(json);

      // 3. Generate File
      final fileBytes = await _repository.generateExportFile(
        settings,
        tenantId,
      );

      // 4. Set Headers
      final fileExtension = settings.format.name.toLowerCase();
      final contentType = settings.format == ExportFormat.csv
          ? 'text/csv'
          : 'application/json';

      final fileName =
          'backup_${DateTime.now().millisecondsSinceEpoch}.$fileExtension';

      return Response.ok(
        fileBytes,
        headers: {
          'Content-Type': contentType,
          'Content-Disposition': 'attachment; filename="$fileName"',
          'Access-Control-Allow-Origin': '*',
        },
      );
    } catch (e, stack) {
      print('Export API Error: $e');
      print(stack);
      return Response.internalServerError(
        body: jsonEncode({'error': 'Export failed', 'details': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
