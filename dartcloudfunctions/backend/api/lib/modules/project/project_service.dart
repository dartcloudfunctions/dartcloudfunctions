import 'package:dartcloudfunctions_api/modules/feature_flag/feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';

import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class ProjectService {
  final ProjectRepository _repository;
  final logger = LOGGING.Logger('ProjectService');

  ProjectService(this._repository);

  /// Create a project with feature flag validation
  Future<Map<String, dynamic>> createProjectWithLimitCheck({
    required String uid,
    required String projectName,
    required String organizationName,
    required String tenantId,
    required String planType,
  }) async {
    try {
      // 1️⃣ Get the max projects limit from feature flag
      final maxProjects = await FeatureFlagService.getNumber(
        'limits.global.max_projects',
        tenantId: tenantId,
        planType: planType,
        defaultValue: DcfEntitlementService.defaultLimitForFlag(
          'limits.global.max_projects',
          planType: planType,
        ),
      );

      // 2️⃣ Get current project count for this authenticated tenant
      final currentProjectCount = await _repository.getProjectsCount(tenantId);

      // 3️⃣ Check if limit is reached
      if (FeatureFlagService.isLimitReached(currentProjectCount, maxProjects)) {
        logger.warning(
          'Project creation failed: limit reached for tenant $tenantId '
          '(current: $currentProjectCount, max: $maxProjects, plan: $planType)',
        );

        return {
          'success': false,
          'error': 'PROJECT_LIMIT_REACHED',
          'message': maxProjects == -1
              ? 'Unable to create project'
              : 'You have reached the maximum number of projects ($maxProjects) for your $planType plan. Please upgrade to create more projects.',
          'details': {
            'currentCount': currentProjectCount,
            'maxAllowed': maxProjects,
            'planType': planType,
          },
        };
      }

      // 4️⃣ Proceed with project creation
      logger.info(
        'Creating project for tenant $tenantId '
        '(${currentProjectCount + 1}/$maxProjects projects)',
      );

      final project = await _repository.createProject(
        tenantId: tenantId,
        uid: uid,
        projectName: projectName,
        organizationName: organizationName,
      );

      logger.info('✅ Project created successfully: ${project.id}');

      return {
        'success': true,
        'project': project.toJson(),
        'usage': {
          'currentCount': currentProjectCount + 1,
          'maxAllowed': maxProjects,
          'remaining': maxProjects == -1
              ? -1
              : maxProjects - (currentProjectCount + 1),
        },
      };
    } catch (e, stackTrace) {
      logger.severe('❌ Error creating project', e, stackTrace);
      return {
        'success': false,
        'error': 'PROJECT_CREATION_FAILED',
        'message': 'Failed to create project: $e',
      };
    }
  }

  /// Get usage statistics for an organization
  Future<Map<String, dynamic>> getProjectUsageStats({
    required String tenantId,
    required String planType,
  }) async {
    try {
      final maxProjects = await FeatureFlagService.getNumber(
        'limits.global.max_projects',
        tenantId: tenantId,
        planType: planType,
        defaultValue: DcfEntitlementService.defaultLimitForFlag(
          'limits.global.max_projects',
          planType: planType,
        ),
      );

      final currentCount = await _repository.getProjectsCount(tenantId);

      return {
        'currentCount': currentCount,
        'maxAllowed': maxProjects,
        'remaining': maxProjects == -1 ? -1 : maxProjects - currentCount,
        'isUnlimited': maxProjects == -1,
        'canCreateMore': !FeatureFlagService.isLimitReached(
          currentCount,
          maxProjects,
        ),
        'planType': planType,
      };
    } catch (e, stackTrace) {
      logger.severe('❌ Error getting usage stats', e, stackTrace);
      rethrow;
    }
  }

  // Keep original methods for backward compatibility
  Future<ProjectModel> createProject({
    required String tenantId,
    required String uid,
    required String projectName,
    required String organizationName,
  }) async {
    return _repository.createProject(
      tenantId: tenantId,
      uid: uid,
      projectName: projectName,
      organizationName: organizationName,
    );
  }

  Future<List<ProjectModel>> listProjects(String tenantId) async {
    return _repository.listProjects(tenantId);
  }

  Future<void> setDefaultProject({
    required String tenantId,
    required String projectId,
  }) async {
    return _repository.setDefaultProject(
      tenantId: tenantId,
      projectId: projectId,
    );
  }

  Future<ProjectModel?> getDefaultProject(String tenantId) async {
    return _repository.getDefaultProject(tenantId);
  }

  Future<int> getProjectsCount(String tenantId) async {
    return _repository.getProjectsCount(tenantId);
  }

  /// Delete a project
  Future<Map<String, dynamic>> deleteProject({
    required String tenantId,
    required String projectId,
    bool confirmIntegrationRemoval = false,
  }) async {
    try {
      logger.info(
        'Requesting deletion for project: $projectId (Tenant: $tenantId)',
      );

      final result = await _repository.deleteProject(
        tenantId: tenantId,
        projectId: projectId,
        confirmIntegrationRemoval: confirmIntegrationRemoval,
      );

      if (result.outcome == ProjectDeletionOutcome.notFound) {
        logger.warning(
          'Delete failed: Project $projectId not found in tenant $tenantId',
        );
        return {
          'success': false,
          'error': 'PROJECT_NOT_FOUND',
          'message':
              'Project not found or you do not have permission to delete it.',
        };
      }

      if (result.outcome == ProjectDeletionOutcome.blockedByFunctions) {
        return {
          'success': false,
          'error': 'PROJECT_HAS_FUNCTIONS',
          'message':
              'Please undeploy and delete all functions before deleting the project.',
          'details': {'function_count': result.functionCount},
        };
      }

      if (result.outcome ==
          ProjectDeletionOutcome.integrationConfirmationRequired) {
        return {
          'success': false,
          'error': 'PROJECT_INTEGRATIONS_CONFIRMATION_REQUIRED',
          'message':
              'This project has cloud integrations. Deleting the project removes only the saved integration configuration; it does not delete AWS, Azure, or GCP resources.',
          'details': {
            'integration_count': result.integrationCount,
            'providers': result.integrationProviders,
          },
        };
      }

      logger.info('🗑️ Project deleted successfully: $projectId');

      return {
        'success': true,
        'message': 'Project deleted successfully',
        'details': {
          'deleted_integrations': result.deletedIntegrationCount,
          'deleted_deployments': result.deletedDeploymentCount,
          'deleted_oauth_clients': result.deletedOAuthClientCount,
        },
      };
    } catch (e, stackTrace) {
      logger.severe('❌ Error deleting project', e, stackTrace);
      return {
        'success': false,
        'error': 'DELETE_FAILED',
        'message': 'Failed to delete project.',
      };
    }
  }
}
