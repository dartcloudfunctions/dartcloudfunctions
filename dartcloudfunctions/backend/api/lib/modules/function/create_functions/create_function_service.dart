import 'package:dartcloudfunctions_api/modules/deploy/pubspec_validation.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class DeleteFunctionResult {
  final bool success;
  final int statusCode;
  final String? code;
  final String message;
  final FunctionModel? function;

  const DeleteFunctionResult._({
    required this.success,
    required this.statusCode,
    required this.message,
    this.code,
    this.function,
  });

  factory DeleteFunctionResult.deleted(FunctionModel function) {
    return DeleteFunctionResult._(
      success: true,
      statusCode: 200,
      message: 'Function deleted successfully',
      function: function,
    );
  }

  factory DeleteFunctionResult.notFound() {
    return const DeleteFunctionResult._(
      success: false,
      statusCode: 404,
      code: 'FUNCTION_NOT_FOUND',
      message: 'Function does not exist',
    );
  }

  factory DeleteFunctionResult.forbidden() {
    return const DeleteFunctionResult._(
      success: false,
      statusCode: 403,
      code: 'UNAUTHORIZED',
      message: 'User not allowed to delete this function',
    );
  }

  factory DeleteFunctionResult.conflict({
    required String code,
    required String message,
    required FunctionModel function,
  }) {
    return DeleteFunctionResult._(
      success: false,
      statusCode: 409,
      code: code,
      message: message,
      function: function,
    );
  }
}

class FunctionService {
  final FunctionRepository _functionRepository;
  final RuntimeVersionService _runtimeVersionService;
  final logger = LOGGING.Logger('FunctionService');
  static const Set<String> _protectedDeleteStatuses = {
    'building',
    'build_success',
    'deploying',
    'deployed',
    'healthy',
    'unhealthy',
  };

  FunctionService(this._functionRepository, this._runtimeVersionService);

  /// Create a function with feature flag validation
  Future<Map<String, dynamic>> createFunctionWithLimitCheck({
    required String projectId,
    required String tenantId,
    required String name,
    required String lastChangeBy,
    required String planType,
    String? description,
    String? accessManagement,
    String? pubspecYaml,
    String? codeFile,
    String? dockerFile,
    String? triggerType,
    String? runtime,
  }) async {
    try {
      // 1️⃣ Get the max functions limit from feature flag
      final maxFunctions = await FeatureFlagService.getNumber(
        'limits.project.max_functions',
        tenantId: tenantId,
        planType: planType,
        contextAttributes: {'projectId': projectId},
        defaultValue: DcfEntitlementService.defaultLimitForFlag(
          'limits.project.max_functions',
          planType: planType,
        ),
      );

      // 2️⃣ Get current function count for this project
      final currentFunctions = await _functionRepository.listByProject(
        projectId,
      );
      final currentFunctionCount = currentFunctions.length;

      // 3️⃣ Check if limit is reached
      if (FeatureFlagService.isLimitReached(
        currentFunctionCount,
        maxFunctions,
      )) {
        logger.warning(
          'Function creation failed: limit reached for project $projectId '
          '(current: $currentFunctionCount, max: $maxFunctions, plan: $planType)',
        );

        return {
          'success': false,
          'error': 'FUNCTION_LIMIT_REACHED',
          'message': maxFunctions == -1
              ? 'Unable to create function'
              : 'You have reached the maximum number of functions ($maxFunctions) for your $planType plan. Please upgrade to create more functions.',
          'details': {
            'currentCount': currentFunctionCount,
            'maxAllowed': maxFunctions,
            'planType': planType,
            'projectId': projectId,
          },
        };
      }

      // 4️⃣ Proceed with function creation
      logger.info(
        'Creating function for project $projectId '
        '(${currentFunctionCount + 1}/$maxFunctions functions)',
      );

      final fn = await _buildDraftFunction(
        projectId: projectId,
        tenantId: tenantId,
        name: name,
        lastChangeBy: lastChangeBy,
        description: description,
        accessManagement: accessManagement,
        pubspecYaml: pubspecYaml,
        codeFile: codeFile,
        dockerFile: dockerFile,
        triggerType: triggerType,
        runtime: runtime,
      );

      final createdFunction = await _functionRepository.create(fn);

      logger.info('✅ Function created successfully: ${createdFunction.id}');

      return {
        'success': true,
        'function': createdFunction.toJson(),
        'usage': {'currentCount': currentFunctionCount + 1},
      };
    } on ArgumentError {
      rethrow;
    } catch (e, stackTrace) {
      logger.severe('❌ Error creating function', e, stackTrace);
      return {
        'success': false,
        'error': 'FUNCTION_CREATION_FAILED',
        'message': 'Failed to create function: $e',
      };
    }
  }

  /// Check if deployment is allowed
  Future<Map<String, dynamic>> canDeploy({
    required String tenantId,
    required String planType,
    required String projectId,
    required String functionId,
  }) async {
    try {
      final canDeploy = await FeatureFlagService.getBoolean(
        'features.compute.can_deploy',
        tenantId: tenantId,
        planType: planType,
        contextAttributes: {'projectId': projectId, 'functionId': functionId},
        defaultValue: DcfEntitlementService.defaultBooleanForFlag(
          'features.compute.can_deploy',
          planType: planType,
        ),
      );

      if (!canDeploy) {
        logger.warning(
          'Deployment blocked for tenant $tenantId (plan: $planType)',
        );

        return {
          'allowed': false,
          'error': 'DEPLOYMENT_NOT_ALLOWED',
          'message':
              'Deployment is not available for your current plan. Please upgrade to deploy functions.',
          'details': {
            'planType': planType,
            'featureRequired': 'compute.can_deploy',
          },
        };
      }

      return {'allowed': true};
    } catch (e) {
      logger.severe('❌ Error checking deployment permission', e);
      return {
        'allowed': false,
        'error': 'PERMISSION_CHECK_FAILED',
        'message': 'Failed to check deployment permission: $e',
      };
    }
  }

  /// Get function usage statistics for a project
  Future<Map<String, dynamic>> getFunctionUsageStats({
    required String projectId,
    required String tenantId,
    required String planType,
  }) async {
    try {
      final maxFunctions = await FeatureFlagService.getNumber(
        'limits.project.max_functions',
        tenantId: tenantId,
        planType: planType,
        contextAttributes: {'projectId': projectId},
        defaultValue: DcfEntitlementService.defaultLimitForFlag(
          'limits.project.max_functions',
          planType: planType,
        ),
      );

      final currentFunctions = await _functionRepository.listByProject(
        projectId,
      );
      final currentCount = currentFunctions.length;

      return {
        'currentCount': currentCount,
        'maxAllowed': maxFunctions,
        'remaining': maxFunctions == -1 ? -1 : maxFunctions - currentCount,
        'isUnlimited': maxFunctions == -1,
        'canCreateMore': !FeatureFlagService.isLimitReached(
          currentCount,
          maxFunctions,
        ),
        'planType': planType,
        'projectId': projectId,
      };
    } catch (e, stackTrace) {
      logger.severe('❌ Error getting function usage stats', e, stackTrace);
      rethrow;
    }
  }

  // Retired legacy deployment entry point. New deployments run through
  // modules/deploy and expose status/events under /projects/{projectId}.
  Future<void> deployFunction(String fnId) async {
    throw UnsupportedError(
      'Legacy function deployment is retired. Use the async deployment API.',
    );
  }

  // Keep original methods for backward compatibility
  Future<FunctionModel> createFunction({
    required String projectId,
    required String tenantId,
    required String name,
    required String lastChangeBy,
    String? description,
    String? accessManagement,
    String? pubspecYaml,
    String? codeFile,
    String? dockerFile,
    String? triggerType,
    String? runtime,
  }) async {
    final fn = await _buildDraftFunction(
      projectId: projectId,
      tenantId: tenantId,
      name: name,
      lastChangeBy: lastChangeBy,
      description: description,
      accessManagement: accessManagement,
      pubspecYaml: pubspecYaml,
      codeFile: codeFile,
      dockerFile: dockerFile,
      triggerType: triggerType,
      runtime: runtime,
    );
    return await _functionRepository.create(fn);
  }

  Future<FunctionModel> saveFunction({
    required String projectId,
    required String tenantId,
    required String name,
    required String lastChangeBy,
    String? description,
    String? accessManagement,
    String? pubspecYaml,
    String? codeFile,
    String? dockerFile,
    String? triggerType,
    String? runtime,
  }) async {
    return createFunction(
      projectId: projectId,
      tenantId: tenantId,
      name: name,
      lastChangeBy: lastChangeBy,
      description: description,
      accessManagement: accessManagement,
      pubspecYaml: pubspecYaml,
      codeFile: codeFile,
      dockerFile: dockerFile,
      triggerType: triggerType,
      runtime: runtime,
    );
  }

  Future<FunctionModel> updateFunction(FunctionModel fn) async {
    final resolvedRuntime = await _runtimeVersionService.resolveStoredRuntime(
      fn.runtime,
    );
    final normalizedPubspec = normalizePubspecForDeployment(
      fn.pubspecYamlFile,
      runtimeVersion: resolvedRuntime,
    );
    return _functionRepository.update(
      FunctionModel(
        id: fn.id,
        projectId: fn.projectId,
        tenantId: fn.tenantId,
        name: fn.name,
        description: fn.description,
        lastChangeBy: fn.lastChangeBy,
        accessManagement: fn.accessManagement,
        codeFile: fn.codeFile,
        pubspecYamlFile: normalizedPubspec,
        dockerFile: fn.dockerFile,
        status: fn.status,
        endpoint: fn.endpoint,
        triggerType: fn.triggerType,
        runtime: resolvedRuntime,
        isDefault: fn.isDefault,
        createdAt: fn.createdAt,
        updatedAt: fn.updatedAt,
      ),
    );
  }

  Future<void> updateFunctionStatus(String fnId, String status) async {
    await _functionRepository.updateStatus(fnId, status);
  }

  Future<void> updateFunctionStatusAndEndpoint(
    String fnId,
    String status,
    String? endpoint,
  ) async {
    await _functionRepository.updateStatusAndEndpoint(fnId, status, endpoint);
  }

  Future<void> updateFunctionEndpoint(String fnId, String endpoint) async {
    await _functionRepository.updateEndpoint(fnId, endpoint);
  }

  Future<List<FunctionModel>> listFunctions(String projectId) async {
    return _functionRepository.listByProject(projectId);
  }

  Future<List<FunctionModel>> listFunctionsByTenant(String tenantId) async {
    return _functionRepository.listByTenant(tenantId);
  }

  Future<List<FunctionModel>> listDeployedFunctions(String projectId) {
    return _functionRepository.listDeployedFunctions(projectId);
  }

  Future<List<FunctionModel>> listNonDraftFunctions(String projectId) {
    return _functionRepository.listNonDraftFunctions(projectId);
  }

  Future<List<FunctionModel>> listDefaultFunctions({
    required String tenantId,
    required String projectId,
  }) {
    return _functionRepository.listDefaultFunctions(
      tenantId: tenantId,
      projectId: projectId,
    );
  }

  Future<Map<String, dynamic>> setDefaultFunction({
    required String tenantId,
    required String planType,
    required String functionId,
  }) async {
    try {
      final function = await _functionRepository.getById(functionId);
      if (function == null || function.tenantId != tenantId) {
        return {
          'success': false,
          'statusCode': 404,
          'error': 'FUNCTION_NOT_FOUND',
          'message': 'Function not found',
        };
      }

      final maxDefaults = await FeatureFlagService.getNumber(
        'limits.project.max_default_functions',
        tenantId: tenantId,
        planType: planType,
        contextAttributes: {'projectId': function.projectId},
        defaultValue: DcfEntitlementService.defaultLimitForFlag(
          'limits.project.max_default_functions',
          planType: planType,
        ),
      );

      final updated = await _functionRepository.setDefaultFunction(
        tenantId: tenantId,
        functionId: functionId,
        maxDefaults: maxDefaults,
      );

      return {
        'success': true,
        'function': updated.toJson(),
        'limits': {'maxDefaultFunctions': maxDefaults},
      };
    } on StateError catch (e) {
      final code = e.message;
      final statusCode = code == 'FUNCTION_NOT_FOUND' ? 404 : 403;
      return {
        'success': false,
        'statusCode': statusCode,
        'error': code,
        'message': code == 'DEFAULT_FUNCTION_LIMIT_REACHED'
            ? 'Default function limit reached for this project.'
            : 'Default functions are not available for the current plan.',
      };
    } catch (e, stackTrace) {
      logger.severe('Error setting default function', e, stackTrace);
      return {
        'success': false,
        'statusCode': 500,
        'error': 'DEFAULT_FUNCTION_UPDATE_FAILED',
        'message': 'Failed to set default function: $e',
      };
    }
  }

  Future<Map<String, dynamic>> getFunctionsSummary(String projectId) {
    return _functionRepository.getFunctionsSummary(projectId);
  }

  Future<FunctionModel?> getFunctionById(String functionId) {
    return _functionRepository.getById(functionId);
  }

  Future<bool> deleteFunction(String functionId) {
    return _functionRepository.delete(functionId);
  }

  Future<DeleteFunctionResult> deleteFunctionForTenant({
    required String functionId,
    required String tenantId,
    Future<void> Function(FunctionModel function)? onBeforeDelete,
  }) async {
    final function = await _functionRepository.getById(functionId);

    if (function == null) {
      return DeleteFunctionResult.notFound();
    }

    if (function.tenantId != tenantId) {
      logger.warning(
        'Delete rejected for function $functionId: tenant $tenantId does not own ${function.tenantId}',
      );
      return DeleteFunctionResult.forbidden();
    }

    if (_isDeleteProtected(function)) {
      final hasEndpoint =
          function.endpoint != null && function.endpoint!.trim().isNotEmpty;
      return DeleteFunctionResult.conflict(
        code: 'FUNCTION_DELETE_CONFLICT',
        message: hasEndpoint
            ? 'Function is already deployed or has a live endpoint. Delete is blocked until deployment cleanup is implemented.'
            : 'Function is currently active or has build/deployment state that cannot be safely deleted yet.',
        function: function,
      );
    }

    if (onBeforeDelete != null) {
      await onBeforeDelete(function);
    }

    final deleted = await _functionRepository.delete(functionId);
    if (!deleted) {
      return DeleteFunctionResult.notFound();
    }

    logger.info('🗑️ Function deleted successfully: $functionId');
    return DeleteFunctionResult.deleted(function);
  }

  Future<List<FunctionModel>> getFunctionsByStatus(String status) async {
    final allFunctions = await _functionRepository.listByProject('');
    return allFunctions.where((fn) => fn.status == status).toList();
  }

  Future<String> resolveRuntime(String? runtime) {
    return _runtimeVersionService.resolveRuntimeSelection(runtime);
  }

  Future<String> resolveStoredRuntime(String? runtime) {
    return _runtimeVersionService.resolveStoredRuntime(runtime);
  }

  bool _isDeleteProtected(FunctionModel function) {
    final normalizedStatus = function.status.trim().toLowerCase();
    if (_protectedDeleteStatuses.contains(normalizedStatus)) {
      return true;
    }

    final endpoint = function.endpoint?.trim();
    return endpoint != null && endpoint.isNotEmpty;
  }

  Future<FunctionModel> _buildDraftFunction({
    required String projectId,
    required String tenantId,
    required String name,
    required String lastChangeBy,
    String? description,
    String? accessManagement,
    String? pubspecYaml,
    String? codeFile,
    String? dockerFile,
    String? triggerType,
    String? runtime,
  }) async {
    final now = DateTime.now();
    final resolvedRuntime = await _runtimeVersionService
        .resolveRuntimeSelection(runtime);
    final normalizedPubspec = normalizePubspecForDeployment(
      pubspecYaml ?? '',
      runtimeVersion: resolvedRuntime,
    );
    return FunctionModel(
      id: generateSafeUniqueId(),
      projectId: projectId,
      tenantId: tenantId,
      name: name,
      description: description ?? '',
      accessManagement: accessManagement ?? '',
      pubspecYamlFile: normalizedPubspec,
      codeFile: codeFile ?? '',
      dockerFile: dockerFile ?? '',
      status: 'draft',
      endpoint: null,
      triggerType: triggerType,
      runtime: resolvedRuntime,
      lastChangeBy: lastChangeBy,
      createdAt: now,
      updatedAt: now,
    );
  }
}
