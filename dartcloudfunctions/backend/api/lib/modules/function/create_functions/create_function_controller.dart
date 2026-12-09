import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/function_upload_http_utils.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:postgres/postgres.dart';

///

typedef _TextFileUploader =
    Future<Map<String, dynamic>> Function({
      String? provider,
      String? bucketName,
      required String projectId,
      required String userId,
      required String fileName,
      required String content,
    });

class FunctionController {
  final FunctionService _functionService;
  final FileUploadService _fileUploadService;
  final PostgresPool _pool;
  final NotificationService _notificationService;
  FunctionController(
    this._functionService,
    this._fileUploadService,
    this._pool,
    this._notificationService,
  );

  // At the top of createFunction method, after extracting tenantId:
  Future<Response> createFunction(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final lastChangeBy =
          userPayload['displayName'] ?? userPayload['uid'] ?? 'unknown';
      String tenantId = userPayload['tenant_id'] ?? '';

      // CRITICAL: Validate tenant_id is present
      if (tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'NO_TENANT_FOUND',
              message:
                  'User does not have a tenant. Please complete signup first.',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // ✅ Extract subscription and plan
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;
      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );

      if (_subscriptionIsPaused(subscription)) {
        return _subscriptionPausedResponse('Function creation is paused.');
      }

      final data = jsonDecode(await req.readAsString());

      // Validate required fields
      if (data['project_id'] == null || data['project_id'].toString().isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'project_id is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (data['name'] == null || data['name'].toString().isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_FUNCTION_NAME',
              message: 'name is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      //  print('✅ Creating function with tenant_id: $tenantId, plan: $planType');

      // ✅ Use the new method with limit check
      final accessMode = _resolveFunctionAccessMode(
        data['access_management'],
        data['trigger_type'],
      );

      final result = await _functionService.createFunctionWithLimitCheck(
        projectId: data['project_id'],
        tenantId: tenantId,
        name: data['name'],
        lastChangeBy: lastChangeBy,
        planType: planType,
        description: data['description'] ?? '',
        accessManagement: accessMode,
        pubspecYaml: data['pubspec_yaml'] ?? '',
        codeFile: data['code_file'] ?? '',
        dockerFile: data['docker_file'] ?? '',
        triggerType: accessMode,
        runtime: data['runtime'],
      );

      // ✅ Check if creation was successful
      if (!result['success']) {
        final statusCode = result['error'] == 'FUNCTION_LIMIT_REACHED'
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

      final fn = FunctionModel.fromJson(result['function']);

      // ✅ TRIGGER NOTIFICATION (Fire & Forget)
      _notificationService.sendNotification(
        tenantId: tenantId,
        type: NotifType.function,
        message: 'New Function "${fn.name}" created by $lastChangeBy.',
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result['function'],
            message: 'Function created (draft)',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(
            code: 'INVALID_RUNTIME',
            message: e.message?.toString() ?? e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ createFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_CREATE_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  //✅ Add new endpoint for function usage
  Future<Response> getFunctionUsage(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;
      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );

      final projectId = req.url.queryParameters['projectId'];

      if (projectId == null) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'projectId query parameter is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final stats = await _functionService.getFunctionUsageStats(
        projectId: projectId,
        tenantId: tenantId,
        planType: planType,
      );

      return Response.ok(
        jsonEncode(successResponse(data: stats)),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ getFunctionUsage error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'USAGE_FETCH_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // Legacy deployment callbacks are retired before go-live. The supported
  // deployment path is the async project deployment API.
  Future<Response> legacyDeploymentLifecycleRetired(Request req) async {
    return Response(
      410,
      body: jsonEncode(
        errorResponse(
          code: 'LEGACY_DEPLOYMENT_LIFECYCLE_RETIRED',
          message:
              'The legacy function deployment webhook lifecycle is retired. '
              'Use POST /api/v1/projects/{projectId}/deployments and poll '
              'the deployment status/events endpoints.',
          meta: {
            'replacement': {
              'createDeployment': '/api/v1/projects/{projectId}/deployments',
              'getDeployment':
                  '/api/v1/projects/{projectId}/deployments/{deploymentId}',
              'getEvents':
                  '/api/v1/projects/{projectId}/deployments/{deploymentId}/events',
            },
          },
        ),
      ),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Future<Response> deployFunction(Request req) async {
    try {
      final fnId = req.params['fnId']!;
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;
      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );

      if (_subscriptionIsPaused(subscription)) {
        return _subscriptionPausedResponse('Function deployment is paused.');
      }

      // Get function to extract project_id
      final function = await _functionService.getFunctionById(fnId);
      if (function == null) {
        return Response.notFound(
          jsonEncode(
            errorResponse(
              code: 'FUNCTION_NOT_FOUND',
              message: 'Function not found',
            ),
          ),
        );
      }

      //  ✅ Check deployment permission
      final permissionCheck = await _functionService.canDeploy(
        tenantId: tenantId,
        planType: planType,
        projectId: function.projectId,
        functionId: fnId,
      );

      if (!(permissionCheck['allowed'] ?? false)) {
        return Response(
          403,
          body: jsonEncode(
            errorResponse(
              code: permissionCheck['error'],
              message: permissionCheck['message'],
              meta: permissionCheck['details'],
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // Proceed with deployment
      await _functionService.deployFunction(fnId);

      // ✅ TRIGGER NOTIFICATION
      _notificationService.sendNotification(
        tenantId: tenantId,
        type: NotifType.function,
        message: 'Deployment started for Function ID: $fnId',
      );

      return Response.ok(
        jsonEncode(
          successResponse(message: 'Function deployment started', data: null),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ deployFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_DEPLOY_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> deleteFunction(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';
      final fnId = req.params['fnId'];

      if (tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'NO_TENANT_FOUND',
              message:
                  'User does not have a tenant. Please complete signup first.',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (fnId == null || fnId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_FUNCTION_ID',
              message: 'Function id is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final deploymentConflict = await _findDeleteBlockingDeployment(
        functionId: fnId,
        tenantId: tenantId,
      );
      if (deploymentConflict != null) {
        return Response(
          409,
          body: jsonEncode(
            errorResponse(
              code: 'FUNCTION_DEPLOYMENT_DELETE_CONFLICT',
              message: deploymentConflict,
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _functionService.deleteFunctionForTenant(
        functionId: fnId,
        tenantId: tenantId,
        onBeforeDelete: (function) =>
            _fileUploadService.deleteFunctionArtifacts(function),
      );

      if (!result.success) {
        return Response(
          result.statusCode,
          body: jsonEncode(
            errorResponse(code: result.code!, message: result.message),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      _notificationService.sendNotification(
        tenantId: tenantId,
        type: NotifType.function,
        message: 'Function "${result.function!.name}" deleted.',
      );

      return Response.ok(
        jsonEncode(
          successResponse(data: {'functionId': fnId}, message: result.message),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('âŒ deleteFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_DELETE_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> saveFunction(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final lastChangeBy = userPayload['uid'] ?? 'unknown';
      final tenantId = userPayload['tenant_id'] ?? '';
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;
      if (_subscriptionIsPaused(subscription)) {
        return _subscriptionPausedResponse('Function creation is paused.');
      }
      final data = jsonDecode(await req.readAsString());
      final accessMode = _resolveFunctionAccessMode(
        data['access_management'],
        data['trigger_type'],
      );

      final fn = await _functionService.saveFunction(
        projectId: data['project_id'],
        tenantId: tenantId,
        name: data['name'],
        lastChangeBy: lastChangeBy,
        description: data['description'],
        accessManagement: accessMode,
        pubspecYaml: data['pubspec_yaml'],
        codeFile: data['code_file'],
        dockerFile: data['docker_file'],
        triggerType: accessMode,
        runtime: data['runtime'],
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: fn.toJson(),
            message: 'Function saved successfully (draft)',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(
            code: 'INVALID_RUNTIME',
            message: e.message?.toString() ?? e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ saveFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_SAVE_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> updateFunction(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final lastChangeBy =
          userPayload['displayName'] ?? userPayload['uid'] ?? 'unknown';
      final tenantId = userPayload['tenant_id']?.toString().trim() ?? '';
      if (tenantId.isEmpty) {
        return Response(
          403,
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_TENANT_CONTEXT',
              message: 'An active tenant membership is required.',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }
      final data = jsonDecode(await req.readAsString());
      if (data is! Map<String, dynamic> ||
          data['id'] is! String ||
          (data['id'] as String).trim().isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_FUNCTION_ID',
              message: 'A function ID is required.',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }
      final fn = await _functionService.getFunctionById(
        (data['id'] as String).trim(),
      );
      if (fn == null || fn.tenantId != tenantId) {
        return Response.notFound(
          jsonEncode(
            errorResponse(
              code: 'FUNCTION_NOT_FOUND',
              message: 'Function not found',
            ),
          ),
        );
      }

      final resolvedRuntime = data.containsKey('runtime')
          ? await _functionService.resolveRuntime(data['runtime']?.toString())
          : await _functionService.resolveStoredRuntime(fn.runtime);
      final accessMode = _resolveFunctionAccessMode(
        data.containsKey('access_management')
            ? data['access_management']
            : fn.accessManagement,
        data.containsKey('trigger_type')
            ? data['trigger_type']
            : fn.triggerType,
      );

      final updateRequest = FunctionModel(
        id: fn.id,
        projectId: fn.projectId,
        tenantId: fn.tenantId,
        name: data['name']?.toString() ?? fn.name,
        description: data['description']?.toString() ?? fn.description,
        lastChangeBy: lastChangeBy,
        accessManagement: accessMode,
        codeFile: data['code_file']?.toString() ?? fn.codeFile,
        pubspecYamlFile: data['pubspec_yaml']?.toString() ?? fn.pubspecYamlFile,
        dockerFile: data['docker_file']?.toString() ?? fn.dockerFile,
        status: data['status']?.toString() ?? fn.status,
        endpoint: data.containsKey('endpoint')
            ? data['endpoint']?.toString()
            : fn.endpoint,
        triggerType: accessMode,
        runtime: resolvedRuntime,
        isDefault: fn.isDefault,
        createdAt: fn.createdAt,
        updatedAt: DateTime.now(),
      );

      final updatedFn = await _functionService.updateFunction(updateRequest);
      return Response.ok(
        jsonEncode(
          successResponse(
            data: updatedFn.toJson(),
            message: 'Function updated successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(
            code: 'INVALID_RUNTIME',
            message: e.message?.toString() ?? e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ updateFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_UPDATE_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> updateFunctionStatus(Request req) async {
    try {
      final data = jsonDecode(await req.readAsString());
      final fnId = data['functionId'];
      final status = data['status'];
      final endpoint = data['endpoint'];

      if (fnId == null || status == null) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_REQUIRED_FIELDS',
              message: 'functionId and status are required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (endpoint != null) {
        await _functionService.updateFunctionStatusAndEndpoint(
          fnId,
          status,
          endpoint,
        );
      } else {
        await _functionService.updateFunctionStatus(fnId, status);
      }

      return Response.ok(
        jsonEncode(
          successResponse(
            message: 'Function status updated successfully',
            data: null,
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ updateFunctionStatus error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'STATUS_UPDATE_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> listFunctions(Request req) async {
    try {
      final projectId = req.params['projectId']!;
      final list = await _functionService.listFunctions(projectId);
      return Response.ok(
        jsonEncode(successResponse(data: list.map((f) => f.toJson()).toList())),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ listFunctions error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_LIST_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> listFunctionsByTenant(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';

      if (tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_TENANT_ID',
              message: 'Tenant ID not found in user context',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final list = await _functionService.listFunctionsByTenant(tenantId);
      return Response.ok(
        jsonEncode(successResponse(data: list.map((f) => f.toJson()).toList())),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ listFunctionsByTenant error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FUNCTION_LIST_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> setDefaultFunction(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id']?.toString() ?? '';
      final subscription = userPayload['subscription'] as Map<String, dynamic>?;
      final planType = FeatureFlagService.extractPlanFromSubscription(
        subscription,
      );
      final functionId = req.params['fnId']?.toString();

      if (tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_TENANT_ID',
              message: 'Tenant ID not found in user context',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (functionId == null || functionId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_FUNCTION_ID',
              message: 'Function id is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _functionService.setDefaultFunction(
        tenantId: tenantId,
        planType: planType,
        functionId: functionId,
      );

      if (!(result['success'] as bool)) {
        return Response(
          result['statusCode'] as int,
          body: jsonEncode(
            errorResponse(
              code: result['error'] as String,
              message: result['message'] as String,
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result['function'],
            message: 'Default function updated successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('setDefaultFunction error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'DEFAULT_FUNCTION_UPDATE_FAILED',
            message: e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> listDefaultFunctions(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id']?.toString() ?? '';
      final projectId = req.params['projectId']?.toString();

      if (tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_TENANT_ID',
              message: 'Tenant ID not found in user context',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (projectId == null || projectId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'Project id is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final list = await _functionService.listDefaultFunctions(
        tenantId: tenantId,
        projectId: projectId,
      );
      return Response.ok(
        jsonEncode(successResponse(data: list.map((f) => f.toJson()).toList())),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('listDefaultFunctions error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'DEFAULT_FUNCTION_LIST_FAILED',
            message: e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> listDeployedFunctions(Request req) async {
    final projectId = req.params['projectId']!;
    final list = await _functionService.listDeployedFunctions(projectId);
    return Response.ok(
      jsonEncode(successResponse(data: list.map((f) => f.toJson()).toList())),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Future<Response> listNonDraftFunctions(Request req) async {
    final projectId = req.params['projectId']!;
    final list = await _functionService.listNonDraftFunctions(projectId);
    return Response.ok(
      jsonEncode(successResponse(data: list.map((f) => f.toJson()).toList())),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Future<Response> getFunctionsSummary(Request req) async {
    final projectId = req.params['projectId']!;
    final summary = await _functionService.getFunctionsSummary(projectId);
    return Response.ok(
      jsonEncode(successResponse(data: summary)),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Future<Response> getFunctionStatusSummary(Request req) async {
    try {
      // Implement global function status summary across all projects for the tenant
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';

      if (tenantId.isEmpty) {
        return Response.ok(
          jsonEncode(
            successResponse(
              data: {
                'total': 0,
                'draft': 0,
                'building': 0,
                'build_failed': 0,
                'deploying': 0,
                'healthy': 0,
                'unhealthy': 0,
              },
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final functions = await _functionService.listFunctionsByTenant(tenantId);

      final summary = {
        'total': functions.length,
        'draft': functions.where((f) => f.status == 'draft').length,
        'building': functions.where((f) => f.status == 'building').length,
        'build_failed': functions
            .where((f) => f.status == 'build_failed')
            .length,
        'deploying': functions.where((f) => f.status == 'deploying').length,
        'healthy': functions.where((f) => f.status == 'healthy').length,
        'unhealthy': functions.where((f) => f.status == 'unhealthy').length,
      };

      return Response.ok(
        jsonEncode(successResponse(data: summary)),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ getFunctionStatusSummary error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'STATUS_SUMMARY_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> getFunctionsByDeploymentStatus(Request req) async {
    try {
      final status = req.url.queryParameters['status'];
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final tenantId = userPayload['tenant_id'] ?? '';

      if (status == null) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_STATUS',
              message: 'Status query parameter is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final functions = await _functionService.listFunctionsByTenant(tenantId);
      final filteredFunctions = functions
          .where((f) => f.status == status)
          .toList();

      return Response.ok(
        jsonEncode(
          successResponse(
            data: filteredFunctions.map((f) => f.toJson()).toList(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ getFunctionsByDeploymentStatus error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'FUNCTIONS_BY_STATUS_FAILED',
            message: e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Upload Dart code file to the project's connected storage provider
  Future<Response> uploadCodeFile(Request req) async {
    return _handleTextFileUpload(
      req,
      defaultFileName: 'main.dart',
      emptyContentMessage: 'File content cannot be empty',
      successMessage: 'Dart code file uploaded successfully',
      failureCode: 'CODE_UPLOAD_FAILED',
      uploader: _fileUploadService.uploadCodeFile,
    );
  }

  Future<Response> uploadDockerFile(Request req) async {
    return _handleTextFileUpload(
      req,
      defaultFileName: 'Dockerfile',
      emptyContentMessage: 'Dockerfile content cannot be empty',
      successMessage: 'Dockerfile uploaded successfully',
      failureCode: 'DOCKER_UPLOAD_FAILED',
      uploader: _fileUploadService.uploadDockerFile,
    );
  }

  Future<Response> uploadYamlFile(Request req) async {
    return _handleTextFileUpload(
      req,
      defaultFileName: 'pubspec.yaml',
      emptyContentMessage: 'YAML content cannot be empty',
      successMessage: 'YAML file uploaded successfully',
      failureCode: 'YAML_UPLOAD_FAILED',
      uploader: _fileUploadService.uploadYamlFile,
    );
  }

  Future<Response> _handleTextFileUpload(
    Request req, {
    required String defaultFileName,
    required String emptyContentMessage,
    required String successMessage,
    required String failureCode,
    required _TextFileUploader uploader,
  }) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final userId = userPayload['uid'] ?? 'unknown';
      final upload = await FunctionUploadHttpUtils.parseMultipartTextFile(
        req,
        defaultFileName: defaultFileName,
      );
      final projectId = upload.projectId;

      if (projectId == null || projectId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'Project ID is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (upload.content.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(code: 'EMPTY_CONTENT', message: emptyContentMessage),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final providerAccessError = _ensureProviderAllowedForStorage(
        userPayload,
        upload.provider,
      );
      if (providerAccessError != null) {
        return providerAccessError;
      }

      final result = await uploader(
        provider: _providerOrSingleAllowedDefault(userPayload, upload.provider),
        bucketName: upload.bucketName,
        projectId: projectId,
        userId: userId,
        fileName: upload.fileName,
        content: upload.content,
      );

      return Response.ok(
        jsonEncode(successResponse(data: result, message: successMessage)),
        headers: {'Content-Type': 'application/json'},
      );
    } on FunctionUploadHttpException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode(errorResponse(code: e.code, message: e.message)),
        headers: {'Content-Type': 'application/json'},
      );
    } on StorageOperationException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode(
          errorResponse(
            code: failureCode,
            message: e.message,
            meta: {'storageErrorCode': e.code},
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ uploadCodeFile error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: failureCode, message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /*
  /// Upload Dockerfile to the project's connected storage provider
  Future<Response> uploadDockerFile(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final userId = userPayload['uid'] ?? 'unknown';

      final body = jsonDecode(await req.readAsString());
      final provider = body['provider']?.toString();
      final bucketName = body['bucketName']?.toString();
      final projectId = body['projectId'];
      final fileName = body['fileName'] ?? 'Dockerfile';
      final content = body['content'] ?? '';

      if (projectId == null || projectId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'Project ID is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (content.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'EMPTY_CONTENT',
              message: 'Dockerfile content cannot be empty',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _fileUploadService.uploadDockerFile(
        provider: provider,
        bucketName: bucketName,
        projectId: projectId,
        userId: userId,
        fileName: fileName,
        content: content,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result,
            message: 'Dockerfile uploaded successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ uploadDockerFile error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'DOCKER_UPLOAD_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Upload YAML file to the project's connected storage provider
  Future<Response> uploadYamlFile(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final userId = userPayload['uid'] ?? 'unknown';

      final body = jsonDecode(await req.readAsString());
      final provider = body['provider']?.toString();
      final bucketName = body['bucketName']?.toString();
      final projectId = body['projectId'];
      final fileName = body['fileName'] ?? 'pubspec.yaml';
      final content = body['content'] ?? '';

      if (projectId == null || projectId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'Project ID is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (content.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'EMPTY_CONTENT',
              message: 'YAML content cannot be empty',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _fileUploadService.uploadYamlFile(
        provider: provider,
        bucketName: bucketName,
        projectId: projectId,
        userId: userId,
        fileName: fileName,
        content: content,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result,
            message: 'YAML file uploaded successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ uploadYamlFile error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'YAML_UPLOAD_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

*/
  /// Get file from the project's connected storage provider
  Future<Response> getFile(Request req) async {
    try {
      final body = jsonDecode(await req.readAsString());
      final provider = body['provider']?.toString();
      final bucketName = body['bucketName']?.toString();
      final projectId = body['projectId']?.toString();
      final filePath = body['filePath'];

      if (filePath == null || filePath.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_FILE_PATH',
              message: 'File path is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final userPayload = req.context['user'] as Map<String, dynamic>;
      final providerAccessError = _ensureProviderAllowedForStorage(
        userPayload,
        provider,
      );
      if (providerAccessError != null) {
        return providerAccessError;
      }

      final effectiveProvider = _providerOrSingleAllowedDefault(
        userPayload,
        provider,
      );

      final content = await _fileUploadService.getFile(
        provider: effectiveProvider,
        bucketName: bucketName,
        projectId: projectId,
        filePath: filePath,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: {
              'provider': effectiveProvider,
              'content': content,
              'filePath': filePath,
              if (bucketName != null) 'bucketName': bucketName,
              if (projectId != null) 'projectId': projectId,
            },
            message: 'File retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ getFile error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'FILE_GET_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// Upload multiple files in batch
  Future<Response> uploadMultipleFiles(Request req) async {
    try {
      final userPayload = req.context['user'] as Map<String, dynamic>;
      final userId = userPayload['uid'] ?? 'unknown';

      final body = jsonDecode(await req.readAsString());
      final provider = body['provider']?.toString();
      final bucketName = body['bucketName']?.toString();
      final projectId = body['projectId'];
      final files = Map<String, String>.from(body['files'] ?? {});

      if (projectId == null || projectId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'MISSING_PROJECT_ID',
              message: 'Project ID is required',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (files.isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            errorResponse(
              code: 'NO_FILES_PROVIDED',
              message: 'No files provided for upload',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final providerAccessError = _ensureProviderAllowedForStorage(
        userPayload,
        provider,
      );
      if (providerAccessError != null) {
        return providerAccessError;
      }

      final result = await _fileUploadService.uploadMultipleFiles(
        provider: _providerOrSingleAllowedDefault(userPayload, provider),
        bucketName: bucketName,
        projectId: projectId,
        userId: userId,
        files: files,
      );

      return Response.ok(
        jsonEncode(
          successResponse(
            data: result,
            message: 'Multiple files uploaded successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ uploadMultipleFiles error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'MULTIPLE_UPLOAD_FAILED', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<String?> _findDeleteBlockingDeployment({
    required String functionId,
    required String tenantId,
  }) async {
    final conn = await _pool.getAppConnection();
    try {
      final rows = await conn.execute(
        Sql.named('''
          SELECT
            id,
            status,
            endpoint,
            provider,
            created_at
          FROM deployments
          WHERE function_id = @functionId
            AND tenant_id = @tenantId
          ORDER BY created_at DESC
          LIMIT 1;
        '''),
        parameters: {'functionId': functionId, 'tenantId': tenantId},
      );

      if (rows.isEmpty) {
        return null;
      }

      final row = rows.first.toColumnMap();
      final status = row['status']?.toString().trim().toLowerCase() ?? '';
      final endpoint = row['endpoint']?.toString().trim() ?? '';
      final provider =
          row['provider']?.toString().trim().toUpperCase() ?? 'CLOUD';

      const activeStatuses = {
        'queued',
        'artifact_staged',
        'running',
        'building',
        'pushing',
        'deploying',
        'succeeded',
      };

      if (activeStatuses.contains(status)) {
        if (endpoint.isNotEmpty || status == 'succeeded') {
          return '$provider deployment is still live for this function. Remove the deployed runtime before deleting the function.';
        }
        return '$provider deployment is still in progress for this function. Wait for it to finish or fail before deleting.';
      }

      return null;
    } finally {
      await conn.close();
    }
  }

  bool _subscriptionIsPaused(Map<String, dynamic>? subscription) {
    final status = subscription?['status']?.toString().trim().toLowerCase();
    return status == 'paused' || status == 'pause';
  }

  Response? _ensureProviderAllowedForStorage(
    Map<String, dynamic> userPayload,
    String? provider,
  ) {
    final entitlement = _entitlementForUser(userPayload);
    final requestedProvider = provider?.trim() ?? '';

    if (requestedProvider.isEmpty) {
      if (entitlement.allowedProviders.isEmpty) {
        return Response(
          403,
          body: jsonEncode(
            errorResponse(
              code: 'PROVIDER_NOT_ALLOWED_FOR_PLAN',
              message:
                  'Storage uploads are not available for the current subscription plan.',
              meta: {
                'planType': entitlement.planType,
                'allowedProviders': entitlement.allowedProviders,
              },
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }
      return null;
    }

    final normalizedProvider = DcfEntitlementService.normalizeProvider(
      requestedProvider,
    );
    if (normalizedProvider.isEmpty) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(
            code: 'INVALID_PROVIDER',
            message: 'Invalid provider. Allowed: azure, aws, gcp',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }

    if (entitlement.allowsProvider(normalizedProvider)) {
      return null;
    }

    return Response(
      403,
      body: jsonEncode(
        errorResponse(
          code: 'PROVIDER_NOT_ALLOWED_FOR_PLAN',
          message:
              '${normalizedProvider.toUpperCase()} storage is not available for the current subscription plan.',
          meta: {
            'planType': entitlement.planType,
            'provider': normalizedProvider,
            'allowedProviders': entitlement.allowedProviders,
          },
        ),
      ),
      headers: {'Content-Type': 'application/json'},
    );
  }

  String? _providerOrSingleAllowedDefault(
    Map<String, dynamic> userPayload,
    String? provider,
  ) {
    final requestedProvider = provider?.trim();
    if (requestedProvider != null && requestedProvider.isNotEmpty) {
      return DcfEntitlementService.normalizeProvider(requestedProvider);
    }

    final allowedProviders = _entitlementForUser(userPayload).allowedProviders;
    if (allowedProviders.length == 1) {
      return allowedProviders.single;
    }

    return provider;
  }

  String _resolveFunctionAccessMode(dynamic access, dynamic triggerType) {
    return _normalizeFunctionAccessMode(triggerType) ??
        _normalizeFunctionAccessMode(access) ??
        'private';
  }

  String? _normalizeFunctionAccessMode(dynamic value) {
    final normalized = value?.toString().trim().toLowerCase().replaceAll(
      '-',
      '_',
    );
    if (normalized == null || normalized.isEmpty) return null;
    if (normalized == 'public' ||
        normalized == 'unauthenticated' ||
        normalized == 'allow_unauthenticated') {
      return 'public';
    }
    if (normalized == 'private' ||
        normalized == 'authenticated' ||
        normalized == 'require_authentication' ||
        normalized == 'no_allow_unauthenticated') {
      return 'private';
    }
    return null;
  }

  DcfPlanEntitlement _entitlementForUser(Map<String, dynamic> userPayload) {
    final subscription = userPayload['subscription'];
    final planType = subscription is Map
        ? subscription['plan']?.toString() ?? 'none'
        : 'none';
    final tenantId = userPayload['tenant_id']?.toString();

    return DcfEntitlementService.resolve(
      tenantId: tenantId == null || tenantId.isEmpty ? 'default' : tenantId,
      planType: planType,
    );
  }

  Response _subscriptionPausedResponse(String message) {
    return Response(
      403,
      body: jsonEncode(
        errorResponse(
          code: 'SUBSCRIPTION_PAUSED',
          message: '$message Resume billing to continue.',
        ),
      ),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
