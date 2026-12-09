import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:postgres/postgres.dart';

class FunctionRepositoryImpl implements FunctionRepository {
  static const String _functionSelectWithActiveDeployment = '''
    SELECT
      f.*,
      d.id AS latest_deployment_id,
      d.status AS latest_deployment_status,
      d.provider AS latest_deployment_provider,
      d.hosting_model AS latest_deployment_hosting_model,
      d.endpoint AS latest_deployment_endpoint,
      d.created_at AS latest_deployment_created_at,
      d.updated_at AS latest_deployment_updated_at
    FROM functions f
    LEFT JOIN LATERAL (
      SELECT
        id,
        status,
        provider,
        hosting_model,
        endpoint,
        created_at,
        updated_at
      FROM deployments
      WHERE function_id = f.id
        AND project_id = f.project_id
        AND status IN (
          'queued',
          'artifact_staged',
          'running',
          'building',
          'pushing',
          'deploying',
          'succeeded'
        )
      ORDER BY
        CASE WHEN status = 'succeeded' THEN 0 ELSE 1 END,
        created_at DESC
      LIMIT 1
    ) d ON TRUE
  ''';

  final PostgresPool? _dbPool;
  final TxSession? _transaction;

  FunctionRepositoryImpl(PostgresPool pool)
    : _dbPool = pool,
      _transaction = null;

  /// The caller owns commit, rollback and connection lifetime. Suite function
  /// writes can therefore commit atomically with their usage receipt. This
  /// constructor does not authenticate or authorize a tenant by itself.
  FunctionRepositoryImpl.inTransaction(TxSession transaction)
    : _transaction = transaction,
      _dbPool = null;

  Future<Session> _session() async =>
      _transaction ?? await _dbPool!.getAppConnection();

  Future<void> _release(Session session) async {
    if (_transaction == null) await (session as Connection).close();
  }

  @override
  Future<FunctionModel> create(FunctionModel fn) async {
    final conn = await _session();
    try {
      final rs = await conn.execute(
        Sql.named('''
          INSERT INTO functions (
            id,
            project_id,
            tenant_id,
            name,
            description,
            access_management,
            pubspec_yaml,
            code_file,
            docker_file,
            status,
            endpoint,
            last_change_by,
            trigger_type,
            runtime,
            is_default
          ) VALUES (
            @id,
            @project_id,
            @tenant_id,
            @name,
            @desc,
            @access,
            @pubspec,
            @code_file,
            @docker,
            @status,
            @endpoint,
            @last_change_by,
            @trigger_type,
            @runtime,
            @is_default
          )
          RETURNING *;
        '''),
        parameters: {
          'id': fn.id,
          'project_id': fn.projectId,
          'tenant_id': fn.tenantId,
          'name': fn.name,
          'desc': fn.description,
          'access': fn.accessManagement,
          'pubspec': fn.pubspecYamlFile,
          'code_file': fn.codeFile,
          'docker': fn.dockerFile,
          'status': fn.status,
          'endpoint': fn.endpoint,
          'last_change_by': fn.lastChangeBy,
          'trigger_type': fn.triggerType,
          'runtime': fn.runtime,
          'is_default': fn.isDefault,
        },
      );
      return FunctionModel.fromJson(rs.first.toColumnMap());
    } catch (e, stackTrace) {
      print('Error in FunctionRepository.create: $e $stackTrace');
      rethrow;
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<FunctionModel> save(FunctionModel fn) => create(fn);

  @override
  Future<FunctionModel> update(FunctionModel fn) async {
    final conn = await _session();
    try {
      final rs = await conn.execute(
        Sql.named('''
          UPDATE functions
          SET
            name = @name,
            description = @desc,
            access_management = @access,
            pubspec_yaml = @pubspec,
            code_file = @code_file,
            docker_file = @docker,
            status = @status,
            endpoint = @endpoint,
            last_change_by = @last_change_by,
            trigger_type = @trigger_type,
            runtime = @runtime,
            is_default = @is_default,
            updated_at = NOW()
          WHERE id = @id
          RETURNING *;
        '''),
        parameters: {
          'id': fn.id,
          'name': fn.name,
          'desc': fn.description,
          'access': fn.accessManagement,
          'pubspec': fn.pubspecYamlFile,
          'code_file': fn.codeFile,
          'docker': fn.dockerFile,
          'status': fn.status,
          'endpoint': fn.endpoint,
          'last_change_by': fn.lastChangeBy,
          'trigger_type': fn.triggerType,
          'runtime': fn.runtime,
          'is_default': fn.isDefault,
        },
      );
      if (rs.isEmpty) {
        throw Exception('Function with id ${fn.id} not found');
      }
      return FunctionModel.fromJson(rs.first.toColumnMap());
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<List<FunctionModel>> listByProject(String projectId) async {
    return _listFunctions(
      whereClause: 'f.project_id = @pid',
      parameters: {'pid': projectId},
    );
  }

  @override
  Future<void> updateStatus(String fnId, String status) async {
    final conn = await _session();
    try {
      await conn.execute(
        Sql.named(
          'UPDATE functions SET status = @status, updated_at = NOW() WHERE id = @id',
        ),
        parameters: {'status': status, 'id': fnId},
      );
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<void> updateStatusAndEndpoint(
    String fnId,
    String status,
    String? endpoint,
  ) async {
    final conn = await _session();
    try {
      await conn.execute(
        Sql.named(
          'UPDATE functions SET status = @status, endpoint = @endpoint, updated_at = NOW() WHERE id = @id',
        ),
        parameters: {'status': status, 'endpoint': endpoint, 'id': fnId},
      );
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<List<FunctionModel>> listDeployedFunctions(String projectId) async {
    return _listFunctions(
      whereClause: "f.project_id = @pid AND f.status = 'deployed'",
      parameters: {'pid': projectId},
    );
  }

  @override
  Future<List<FunctionModel>> listNonDraftFunctions(String projectId) async {
    return _listFunctions(
      whereClause: "f.project_id = @pid AND f.status != 'draft'",
      parameters: {'pid': projectId},
    );
  }

  @override
  Future<List<FunctionModel>> listDefaultFunctions({
    required String tenantId,
    required String projectId,
  }) async {
    return _listFunctions(
      whereClause:
          'f.tenant_id = @tenantId AND f.project_id = @projectId AND f.is_default = TRUE',
      parameters: {'tenantId': tenantId, 'projectId': projectId},
    );
  }

  @override
  Future<FunctionModel> setDefaultFunction({
    required String tenantId,
    required String functionId,
    required int maxDefaults,
  }) async {
    if (maxDefaults < 1) {
      throw StateError('DEFAULT_FUNCTIONS_DISABLED');
    }

    final conn = await _session();
    try {
      final targetRows = await conn.execute(
        Sql.named('''
          SELECT *
          FROM functions
          WHERE id = @functionId AND tenant_id = @tenantId
          LIMIT 1
        '''),
        parameters: {'functionId': functionId, 'tenantId': tenantId},
      );

      if (targetRows.isEmpty) {
        throw StateError('FUNCTION_NOT_FOUND');
      }

      final target = FunctionModel.fromJson(targetRows.first.toColumnMap());
      if (maxDefaults == 1) {
        await conn.execute(
          Sql.named('''
            UPDATE functions
            SET is_default = FALSE,
                updated_at = NOW()
            WHERE tenant_id = @tenantId
              AND project_id = @projectId
              AND is_default = TRUE
          '''),
          parameters: {'tenantId': tenantId, 'projectId': target.projectId},
        );
      } else if (!target.isDefault) {
        final countRows = await conn.execute(
          Sql.named('''
            SELECT COUNT(*) AS c
            FROM functions
            WHERE tenant_id = @tenantId
              AND project_id = @projectId
              AND is_default = TRUE
          '''),
          parameters: {'tenantId': tenantId, 'projectId': target.projectId},
        );
        final currentDefaults = countRows.first.toColumnMap()['c'] as int;
        if (currentDefaults >= maxDefaults) {
          throw StateError('DEFAULT_FUNCTION_LIMIT_REACHED');
        }
      }

      final updatedRows = await conn.execute(
        Sql.named('''
          UPDATE functions
          SET is_default = TRUE,
              updated_at = NOW()
          WHERE id = @functionId AND tenant_id = @tenantId
          RETURNING *;
        '''),
        parameters: {'functionId': functionId, 'tenantId': tenantId},
      );

      return FunctionModel.fromJson(updatedRows.first.toColumnMap());
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<Map<String, dynamic>> getFunctionsSummary(String projectId) async {
    final conn = await _session();
    try {
      final total = await conn.execute(
        Sql.named(
          'SELECT COUNT(*) as c FROM functions WHERE project_id = @pid',
        ),
        parameters: {'pid': projectId},
      );

      final deployed = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'deployed'",
        ),
        parameters: {'pid': projectId},
      );

      final draft = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'draft'",
        ),
        parameters: {'pid': projectId},
      );

      final building = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'building'",
        ),
        parameters: {'pid': projectId},
      );

      final deploying = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'deploying'",
        ),
        parameters: {'pid': projectId},
      );

      final healthy = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'healthy'",
        ),
        parameters: {'pid': projectId},
      );

      final unhealthy = await conn.execute(
        Sql.named(
          "SELECT COUNT(*) as c FROM functions WHERE project_id = @pid AND status = 'unhealthy'",
        ),
        parameters: {'pid': projectId},
      );

      final invocations = await conn.execute(
        Sql.named(
          'SELECT COALESCE(SUM(invocations), 0) as c FROM functions WHERE project_id = @pid',
        ),
        parameters: {'pid': projectId},
      );

      final alerts = await conn.execute(
        Sql.named(
          'SELECT COALESCE(SUM(alerts), 0) as c FROM functions WHERE project_id = @pid',
        ),
        parameters: {'pid': projectId},
      );

      return {
        'totalFunctions': total.first[0],
        'deployedFunctions': deployed.first[0],
        'draftFunctions': draft.first[0],
        'buildingFunctions': building.first[0],
        'deployingFunctions': deploying.first[0],
        'healthyFunctions': healthy.first[0],
        'unhealthyFunctions': unhealthy.first[0],
        'totalInvocations': invocations.first[0],
        'totalAlerts': alerts.first[0],
      };
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<FunctionModel?> getById(String functionId) async {
    final conn = await _session();
    try {
      final rs = await conn.execute(
        Sql.named('SELECT * FROM functions WHERE id = @id'),
        parameters: {'id': functionId},
      );
      return rs.isEmpty ? null : FunctionModel.fromJson(rs.first.toColumnMap());
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<bool> delete(String functionId) async {
    final conn = await _session();
    try {
      final rs = await conn.execute(
        Sql.named('DELETE FROM functions WHERE id = @id'),
        parameters: {'id': functionId},
      );
      return rs.affectedRows > 0;
    } finally {
      await _release(conn);
    }
  }

  @override
  Future<List<FunctionModel>> listByTenant(String tenantId) async {
    return _listFunctions(
      whereClause: 'f.tenant_id = @tid',
      parameters: {'tid': tenantId},
    );
  }

  @override
  Future<void> updateEndpoint(String fnId, String endpoint) async {
    final conn = await _session();
    try {
      await conn.execute(
        Sql.named(
          'UPDATE functions SET endpoint = @endpoint, updated_at = NOW() WHERE id = @id',
        ),
        parameters: {'endpoint': endpoint, 'id': fnId},
      );
    } finally {
      await _release(conn);
    }
  }

  Future<List<FunctionModel>> _listFunctions({
    required String whereClause,
    required Map<String, dynamic> parameters,
  }) async {
    final conn = await _session();
    try {
      final rs = await conn.execute(
        Sql.named('''
          $_functionSelectWithActiveDeployment
          WHERE $whereClause
          ORDER BY f.created_at DESC
        '''),
        parameters: parameters,
      );
      return rs
          .map((row) => FunctionModel.fromJson(row.toColumnMap()))
          .toList();
    } finally {
      await _release(conn);
    }
  }
}
