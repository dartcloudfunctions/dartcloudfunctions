import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';

typedef BillingLifecycleLimitResolver =
    Future<int> Function(
      String flagKey, {
      required String tenantId,
      required String planType,
      Map<String, Object?>? contextAttributes,
      required int defaultValue,
    });

class BillingLifecycleService {
  static const Set<String> removableFunctionStatuses = {'draft', 'saved'};
  static const Set<String> activeFunctionStatuses = {
    'building',
    'build_success',
    'deploying',
    'deployed',
    'healthy',
    'unhealthy',
  };

  final ProjectRepository _projectRepository;
  final FunctionRepository _functionRepository;
  final BillingLifecycleLimitResolver _limitResolver;

  BillingLifecycleService({
    required ProjectRepository projectRepository,
    required FunctionRepository functionRepository,
    BillingLifecycleLimitResolver limitResolver = featureFlagLimitResolver,
  }) : _projectRepository = projectRepository,
       _functionRepository = functionRepository,
       _limitResolver = limitResolver;

  static Future<int> featureFlagLimitResolver(
    String flagKey, {
    required String tenantId,
    required String planType,
    Map<String, Object?>? contextAttributes,
    required int defaultValue,
  }) {
    return FeatureFlagService.getNumber(
      flagKey,
      tenantId: tenantId,
      planType: planType,
      contextAttributes: contextAttributes,
      defaultValue: defaultValue,
    );
  }

  Future<Map<String, dynamic>> buildDowngradePreview({
    required String tenantId,
    required String targetPlan,
  }) async {
    final normalizedTargetPlan = _normalizePlan(targetPlan);
    final maxProjects = await _limitResolver(
      'limits.global.max_projects',
      tenantId: tenantId,
      planType: normalizedTargetPlan,
      defaultValue: DcfEntitlementService.defaultLimitForFlag(
        'limits.global.max_projects',
        planType: normalizedTargetPlan,
      ),
    );
    final maxFunctions = await _limitResolver(
      'limits.project.max_functions',
      tenantId: tenantId,
      planType: normalizedTargetPlan,
      defaultValue: DcfEntitlementService.defaultLimitForFlag(
        'limits.project.max_functions',
        planType: normalizedTargetPlan,
      ),
    );
    final maxDefaultFunctions = await _limitResolver(
      'limits.project.max_default_functions',
      tenantId: tenantId,
      planType: normalizedTargetPlan,
      defaultValue: DcfEntitlementService.defaultLimitForFlag(
        'limits.project.max_default_functions',
        planType: normalizedTargetPlan,
      ),
    );

    final projects = await _projectRepository.listProjects(tenantId);
    final defaultProjects = projects.where((project) => project.isDefault);
    final projectOverage = _overage(projects.length, maxProjects);
    final projectSelectionRequired = projectOverage > 0;

    final projectPreviews = <Map<String, dynamic>>[];
    final draftFunctionsToRemove = <Map<String, dynamic>>[];
    final deployedFunctionBlockers = <Map<String, dynamic>>[];
    final defaultFunctionSelectionRequired = <Map<String, dynamic>>[];

    for (final project in projects) {
      final functions =
          (await _functionRepository.listByProject(
              project.id,
            )).where((function) => function.tenantId == tenantId).toList()
            ..sort(_newestFunctionsFirst);

      final defaultFunctions = functions
          .where((function) => function.isDefault)
          .toList();
      if (maxDefaultFunctions != -1 &&
          defaultFunctions.length > maxDefaultFunctions) {
        defaultFunctionSelectionRequired.add({
          'projectId': project.id,
          'maxAllowed': maxDefaultFunctions,
          'currentCount': defaultFunctions.length,
          'defaultFunctions': defaultFunctions.map(_functionSummary).toList(),
        });
      }

      final functionOverage = _overage(functions.length, maxFunctions);
      final removableDrafts =
          functions
              .where(_isRemovableDraft)
              .where((function) => !function.isDefault)
              .toList()
            ..sort(_oldestFunctionsFirst);

      final removalsForProject = removableDrafts
          .take(functionOverage)
          .map(_functionSummary)
          .toList();
      draftFunctionsToRemove.addAll(removalsForProject);

      final remainingOverage = functionOverage - removalsForProject.length;
      final blockersForProject = remainingOverage <= 0
          ? const <Map<String, dynamic>>[]
          : functions
                .where((function) => !function.isDefault)
                .where(_isActiveOrDeployed)
                .take(remainingOverage)
                .map(_functionSummary)
                .toList();
      deployedFunctionBlockers.addAll(blockersForProject);

      projectPreviews.add({
        'project': _projectSummary(project),
        'functionCount': functions.length,
        'defaultFunctionCount': defaultFunctions.length,
        'functionLimit': maxFunctions,
        'functionOverage': functionOverage,
        'draftFunctionsToRemove': removalsForProject,
        'activeFunctionBlockers': blockersForProject,
        'defaultFunctions': defaultFunctions.map(_functionSummary).toList(),
      });
    }

    final requiresSelection =
        projectSelectionRequired ||
        defaultFunctionSelectionRequired.isNotEmpty ||
        deployedFunctionBlockers.isNotEmpty;

    return {
      'tenantId': tenantId,
      'targetPlan': normalizedTargetPlan,
      'entitlement': DcfEntitlementService.resolve(
        tenantId: tenantId,
        planType: normalizedTargetPlan,
      ).toJson(),
      'limits': {
        'maxProjects': maxProjects,
        'maxFunctionsPerProject': maxFunctions,
        'maxDefaultFunctionsPerProject': maxDefaultFunctions,
      },
      'current': {
        'projectCount': projects.length,
        'defaultProjects': defaultProjects.map(_projectSummary).toList(),
      },
      'projectOverage': projectOverage,
      'projectSelectionRequired': projectSelectionRequired,
      'defaultFunctionSelectionRequired': defaultFunctionSelectionRequired,
      'draftFunctionsToRemove': draftFunctionsToRemove,
      'deployedFunctionBlockers': deployedFunctionBlockers,
      'projects': projectPreviews,
      'requiresConfirmation': draftFunctionsToRemove.isNotEmpty,
      'requiresSelection': requiresSelection,
      'canEnforce': !requiresSelection,
    };
  }

  Future<Map<String, dynamic>> enforceConfirmedDowngrade({
    required String tenantId,
    required String targetPlan,
  }) async {
    final preview = await buildDowngradePreview(
      tenantId: tenantId,
      targetPlan: targetPlan,
    );

    if (preview['requiresSelection'] == true) {
      return {
        'success': false,
        'error': 'DOWNGRADE_SELECTION_REQUIRED',
        'message':
            'Downgrade requires explicit project/function selections before cleanup can run.',
        'preview': preview,
      };
    }

    final removals = (preview['draftFunctionsToRemove'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final removedFunctionIds = <String>[];
    for (final removal in removals) {
      final functionId = removal['id']?.toString();
      if (functionId == null || functionId.isEmpty) {
        continue;
      }
      final deleted = await _functionRepository.delete(functionId);
      if (deleted) {
        removedFunctionIds.add(functionId);
      }
    }

    return {
      'success': true,
      'targetPlan': preview['targetPlan'],
      'removedDraftFunctionIds': removedFunctionIds,
      'preview': preview,
    };
  }

  static bool isPausedSubscription(Map<String, dynamic>? subscription) {
    final status = subscription?['status']?.toString().trim().toLowerCase();
    return status == 'paused' || status == 'pause';
  }

  static String _normalizePlan(String value) {
    return SubscriptionTierX.fromString(
      DcfEntitlementService.normalizePlan(value),
    ).name;
  }

  static int _overage(int currentCount, int maxAllowed) {
    if (maxAllowed == -1) {
      return 0;
    }
    return currentCount > maxAllowed ? currentCount - maxAllowed : 0;
  }

  static bool _isRemovableDraft(FunctionModel function) {
    return removableFunctionStatuses.contains(
      function.status.trim().toLowerCase(),
    );
  }

  static bool _isActiveOrDeployed(FunctionModel function) {
    final status = function.status.trim().toLowerCase();
    final endpoint = function.endpoint?.trim();
    return activeFunctionStatuses.contains(status) ||
        (endpoint != null && endpoint.isNotEmpty);
  }

  static int _newestFunctionsFirst(FunctionModel a, FunctionModel b) {
    return b.createdAt.compareTo(a.createdAt);
  }

  static int _oldestFunctionsFirst(FunctionModel a, FunctionModel b) {
    return a.createdAt.compareTo(b.createdAt);
  }

  static Map<String, dynamic> _projectSummary(ProjectModel project) {
    return {
      'id': project.id,
      'name': project.projectName,
      'organizationName': project.organizationName,
      'isDefault': project.isDefault,
      'createdAt': project.createdAt.toIso8601String(),
    };
  }

  static Map<String, dynamic> _functionSummary(FunctionModel function) {
    return {
      'id': function.id,
      'projectId': function.projectId,
      'name': function.name,
      'status': function.status,
      'isDefault': function.isDefault,
      'endpoint': function.endpoint,
      'createdAt': function.createdAt.toIso8601String(),
    };
  }
}
