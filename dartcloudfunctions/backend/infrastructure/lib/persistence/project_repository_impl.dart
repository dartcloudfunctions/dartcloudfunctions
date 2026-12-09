import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:postgres/postgres.dart';

class ProjectRepositoryImpl implements ProjectRepository {
  final PostgresPool _dbPool;

  ProjectRepositoryImpl(this._dbPool);

  /// Create a new project
  @override
  Future<ProjectModel> createProject({
    required String tenantId,
    required String uid,
    required String projectName,
    required String organizationName,
  }) async {
    final conn = await _dbPool.getAppConnection();
    try {
      // Check if this is the first project for the organization
      final rs = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) AS c FROM projects WHERE tenant_id=@tenantId",
        ),
        parameters: {'tenantId': tenantId},
      );
      final count = rs.first.toColumnMap()['c'] as int;

      final isDefault = count == 0; // first project becomes default

      // If setting default, unset others
      if (isDefault) {
        await conn.execute(
          Sql.named(
            "UPDATE projects SET is_default = FALSE WHERE tenant_id=@tenantId",
          ),
          parameters: {'tenantId': tenantId},
        );
      }

      final rs2 = await conn.execute(
        Sql.named("""
          INSERT INTO projects 
          (id, uid, tenant_id, organization_name, project_name, is_default, created_at, updated_at)
          VALUES (@id, @uid, @tenantId, @orgName, @projName, @isDefault, NOW(), NOW())
          RETURNING *;
        """),
        parameters: {
          'id': generateSafeUniqueId(),
          'uid': uid,
          'tenantId': tenantId,
          'orgName': organizationName,
          'projName': projectName,
          'isDefault': isDefault,
        },
      );

      return ProjectModel.fromJson(rs2.first.toColumnMap());
    } finally {
      await conn.close();
    }
  }

  /// List projects under an organization
  @override
  Future<List<ProjectModel>> listProjects(String tenantId) async {
    final conn = await _dbPool.getAppConnection();
    try {
      final rs = await conn.execute(
        Sql.named(
          "SELECT * FROM projects WHERE tenant_id=@tenantId ORDER BY created_at DESC",
        ),
        parameters: {'tenantId': tenantId},
      );

      return rs.map((row) => ProjectModel.fromJson(row.toColumnMap())).toList();
    } finally {
      await conn.close();
    }
  }

  /// Set a specific project as default within an organization
  @override
  Future<void> setDefaultProject({
    required String tenantId,
    required String projectId,
  }) async {
    final conn = await _dbPool.getAppConnection();
    try {
      // Unset others
      await conn.execute(
        Sql.named("""
          UPDATE projects 
          SET is_default = FALSE 
          WHERE tenant_id=@tenantId
        """),
        parameters: {'tenantId': tenantId},
      );

      // Set new default
      await conn.execute(
        Sql.named("""
          UPDATE projects 
          SET is_default = TRUE 
          WHERE id=@pid AND tenant_id=@tenantId
        """),
        parameters: {'pid': projectId, 'tenantId': tenantId},
      );
    } finally {
      await conn.close();
    }
  }

  /// Get the default project for an organization
  @override
  Future<ProjectModel?> getDefaultProject(String tenantId) async {
    final conn = await _dbPool.getAppConnection();
    try {
      final rs = await conn.execute(
        Sql.named("""
          SELECT * FROM projects 
          WHERE tenant_id=@tenantId AND is_default = TRUE
          LIMIT 1
        """),
        parameters: {'tenantId': tenantId},
      );

      if (rs.isEmpty) {
        return null;
      }

      return ProjectModel.fromJson(rs.first.toColumnMap());
    } finally {
      await conn.close();
    }
  }

  /// Get the count of projects for an organization
  @override
  Future<int> getProjectsCount(String tenantId) async {
    final conn = await _dbPool.getAppConnection();
    try {
      final rs = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) AS count FROM projects WHERE tenant_id=@tenantId",
        ),
        parameters: {'tenantId': tenantId},
      );

      return rs.first.toColumnMap()['count'] as int;
    } finally {
      await conn.close();
    }
  }

  /// Deletes an owned project and strictly project-scoped database records.
  ///
  /// Functions deliberately block deletion. This prevents the database's
  /// cascading foreign keys from silently deleting function or cloud lifecycle
  /// state before the customer uses the normal undeploy/delete flow.
  @override
  Future<ProjectDeletionResult> deleteProject({
    required String tenantId,
    required String projectId,
    bool confirmIntegrationRemoval = false,
  }) async {
    final conn = await _dbPool.getAppConnection();
    try {
      return await conn.runTx((tx) async {
        final projectRows = await tx.execute(
          Sql.named('''
            SELECT id
            FROM projects
            WHERE id = @id AND tenant_id = @tenantId
            FOR UPDATE
          '''),
          parameters: {'id': projectId, 'tenantId': tenantId},
        );

        if (projectRows.isEmpty) {
          return const ProjectDeletionResult(
            outcome: ProjectDeletionOutcome.notFound,
          );
        }

        final functionRows = await tx.execute(
          Sql.named('''
            SELECT COUNT(*) AS count
            FROM functions
            WHERE project_id = @id AND tenant_id = @tenantId
          '''),
          parameters: {'id': projectId, 'tenantId': tenantId},
        );
        final functionCount = functionRows.first.toColumnMap()['count'] as int;
        if (functionCount > 0) {
          return ProjectDeletionResult(
            outcome: ProjectDeletionOutcome.blockedByFunctions,
            functionCount: functionCount,
          );
        }

        final integrationRows = await tx.execute(
          Sql.named('''
            SELECT provider
            FROM project_integrations
            WHERE project_id = @id
            ORDER BY provider
          '''),
          parameters: {'id': projectId},
        );
        final integrationProviders = integrationRows
            .map((row) => row.toColumnMap()['provider']?.toString() ?? '')
            .where((provider) => provider.isNotEmpty)
            .toSet()
            .toList();
        final integrationCount = integrationRows.length;

        if (integrationCount > 0 && !confirmIntegrationRemoval) {
          return ProjectDeletionResult(
            outcome: ProjectDeletionOutcome.integrationConfirmationRequired,
            integrationCount: integrationCount,
            integrationProviders: integrationProviders,
          );
        }

        final deletedOAuthClients = await tx.execute(
          Sql.named('''
            DELETE FROM oauth2_clients
            WHERE project_id = @id AND tenant_id = @tenantId
          '''),
          parameters: {'id': projectId, 'tenantId': tenantId},
        );
        final deletedIntegrations = await tx.execute(
          Sql.named('DELETE FROM project_integrations WHERE project_id = @id'),
          parameters: {'id': projectId},
        );
        final deletedDeployments = await tx.execute(
          Sql.named('''
            DELETE FROM deployments
            WHERE project_id = @id
              AND (tenant_id = @tenantId OR tenant_id IS NULL)
          '''),
          parameters: {'id': projectId, 'tenantId': tenantId},
        );
        final deletedProject = await tx.execute(
          Sql.named('''
            DELETE FROM projects
            WHERE id = @id AND tenant_id = @tenantId
          '''),
          parameters: {'id': projectId, 'tenantId': tenantId},
        );

        if (deletedProject.affectedRows != 1) {
          throw StateError('PROJECT_DELETE_RACE');
        }

        return ProjectDeletionResult(
          outcome: ProjectDeletionOutcome.deleted,
          integrationCount: integrationCount,
          integrationProviders: integrationProviders,
          deletedIntegrationCount: deletedIntegrations.affectedRows,
          deletedDeploymentCount: deletedDeployments.affectedRows,
          deletedOAuthClientCount: deletedOAuthClients.affectedRows,
        );
      });
    } finally {
      await conn.close();
    }
  }
}
