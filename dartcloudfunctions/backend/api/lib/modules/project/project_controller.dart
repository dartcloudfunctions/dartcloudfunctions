import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/project/project_service.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:shelf/shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class ProjectController {
  final ProjectService _service;
  final logger = LOGGING.Logger('ProjectController');

  ProjectController(this._service);

  /// POST /api/v1/create-projects (with feature flag validation)
  Future<Response> createProject(Request req) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final body = jsonDecode(await req.readAsString());

      final uid = userPayload['uid']?.toString();
      final projectName = body['project_name']?.toString();
      final organizationName = body['organization_name']?.toString();

      // Extract tenant_id and subscription from user context
      final tenantId = _tenantId(userPayload);
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;

      if (uid == null || projectName == null || organizationName == null) {
        return Response(
          400,
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_REQUIRED_FIELDS',
              message:
                  'Missing required fields: project_name, organization_name',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      // Extract plan from subscription
      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );

      logger.info(
        '📦 Creating project for tenant: $tenantId (plan: $planType)',
      );

      // Create project with limit check
      final result = await _service.createProjectWithLimitCheck(
        uid: uid,
        projectName: projectName,
        organizationName: organizationName,
        tenantId: tenantId,
        planType: planType,
      );

      if (!result['success']) {
        final statusCode = result['error'] == 'PROJECT_LIMIT_REACHED'
            ? 403
            : 500;
        return Response(
          statusCode,
          body: jsonEncode(
            errorResponse(
              code: result['error'],
              message: result['message'],
              meta: result['details'],
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result['project'],
            message: 'Project created successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      logger.severe('❌ Error in createProject', e, stackTrace);
      return Response(
        500,
        body: jsonEncode(
          errorResponse(
            code: 'INTERNAL_SERVER_ERROR',
            message: 'Failed to create project: $e',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// GET /api/v1/projects-usage/:organizationName
  Future<Response> getProjectUsage(Request req, String organizationName) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;

      if (tenantId == null) {
        return _missingTenantResponse();
      }

      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );

      final stats = await _service.getProjectUsageStats(
        tenantId: tenantId,
        planType: planType,
      );

      return Response.ok(
        jsonEncode(successResponse(data: stats)),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      logger.severe('❌ Error getting project usage', e);
      return Response(
        500,
        body: jsonEncode({'error': 'Internal server error: $e'}),
      );
    }
  }

  // Keep original methods
  Future<Response> listProjects(Request req, String organizationName) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      final projects = await _service.listProjects(tenantId);
      return Response.ok(
        jsonEncode(
          successResponse(data: projects.map((p) => p.toJson()).toList()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Internal server error: $e'}),
      );
    }
  }

  Future<Response> setDefaultProject(Request req) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      final body = jsonDecode(await req.readAsString());
      final projectId = body['project_id']?.toString();

      if (projectId == null || projectId.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'Missing project_id'}));
      }

      await _service.setDefaultProject(
        tenantId: tenantId,
        projectId: projectId,
      );

      return Response.ok(jsonEncode({'success': true}));
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Internal server error: $e'}),
      );
    }
  }

  Future<Response> getDefaultProject(
    Request req,
    String organizationName,
  ) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      final project = await _service.getDefaultProject(tenantId);

      if (project == null) {
        return Response(
          404,
          body: jsonEncode({'error': 'No default project found'}),
        );
      }

      return Response.ok(
        jsonEncode(successResponse(data: project.toJson())),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Internal server error: $e'}),
      );
    }
  }

  Future<Response> getProjectsCount(
    Request req,
    String organizationName,
  ) async {
    try {
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      final count = await _service.getProjectsCount(tenantId);

      return Response.ok(
        jsonEncode({'count': count}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response(
        500,
        body: jsonEncode({'error': 'Internal server error: $e'}),
      );
    }
  }

  /// DELETE /api/v1/delete-project
  Future<Response> deleteProject(Request req) async {
    try {
      // 1. Auth Check
      final userPayload = _userPayload(req);
      if (userPayload == null) {
        return _unauthorizedResponse();
      }

      final tenantId = _tenantId(userPayload);
      if (tenantId == null || tenantId.isEmpty) {
        return _missingTenantResponse();
      }

      // 2. Parse Body
      final decodedBody = jsonDecode(await req.readAsString());
      if (decodedBody is! Map<String, dynamic>) {
        return _invalidDeleteRequestResponse();
      }
      final projectId = decodedBody['project_id']?.toString().trim();
      final confirmIntegrationRemoval =
          decodedBody['confirm_integration_removal'] == true;

      if (projectId == null || projectId.isEmpty) {
        return _invalidDeleteRequestResponse();
      }

      // 3. Call Service
      final result = await _service.deleteProject(
        tenantId: tenantId,
        projectId: projectId,
        confirmIntegrationRemoval: confirmIntegrationRemoval,
      );

      // 4. Handle Errors
      if (!result['success']) {
        final statusCode = switch (result['error']) {
          'PROJECT_NOT_FOUND' => 404,
          'PROJECT_HAS_FUNCTIONS' ||
          'PROJECT_INTEGRATIONS_CONFIRMATION_REQUIRED' => 409,
          _ => 500,
        };
        return Response(
          statusCode,
          body: jsonEncode(
            errorResponse(
              code: result['error'],
              message: result['message'],
              meta: result['details'] as Map<String, dynamic>?,
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // 5. Success
      return Response.ok(
        jsonEncode(
          successResponse(
            message: result['message'],
            data: {
              'deleted_id': projectId,
              ...?result['details'] as Map<String, dynamic>?,
            },
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } on FormatException {
      return _invalidDeleteRequestResponse();
    } catch (e) {
      logger.severe('❌ Error in deleteProject controller', e);
      return Response(
        500,
        body: jsonEncode(
          errorResponse(
            code: 'INTERNAL_SERVER_ERROR',
            message: 'Failed to delete project.',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Response _invalidDeleteRequestResponse() => Response(
    400,
    body: jsonEncode(
      errorResponse(
        code: 'INVALID_PROJECT_ID',
        message: 'A non-empty project_id is required.',
      ),
    ),
    headers: {'Content-Type': 'application/json'},
  );

  Map<String, dynamic>? _userPayload(Request req) =>
      req.context['user'] as Map<String, dynamic>?;

  String? _tenantId(Map<String, dynamic> userPayload) =>
      userPayload['tenant_id']?.toString();

  Response _unauthorizedResponse() => Response(
    401,
    body: jsonEncode(
      errorResponse(code: 'UNAUTHORIZED', message: 'User not authenticated'),
    ),
    headers: {'Content-Type': 'application/json'},
  );

  Response _missingTenantResponse() => Response(
    400,
    body: jsonEncode(
      errorResponse(
        code: 'NO_TENANT_FOUND',
        message: 'User does not have a tenant. Please complete signup first.',
      ),
    ),
    headers: {'Content-Type': 'application/json'},
  );
}
