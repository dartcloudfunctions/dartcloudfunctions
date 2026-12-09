import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';
import 'package:postgres/postgres.dart';
import 'suite_access.dart';

class SuiteFunctionConflict implements Exception {}

/// Native draft operations within the caller's resource-accounted transaction.
/// Resolve current canonical membership before constructing this adapter. It
/// never starts cloud work, uploads objects or sends notifications from a TX.
class SuiteFunctionStore {
  SuiteFunctionStore(this.transaction, this.principal)
    : _repository = FunctionRepositoryImpl.inTransaction(transaction) {
    if (!SuiteAccessResolver.uuid.hasMatch(principal.organizationId) ||
        principal.tenantId != suiteTenantId(principal.organizationId) ||
        !SuiteAccessResolver.uuid.hasMatch(principal.applicationId) ||
        principal.projectId != 'suite-${principal.applicationId}' ||
        !['owner', 'admin', 'viewer'].contains(principal.role) ||
        principal.revision < 1) {
      throw SuiteAccessDenied();
    }
  }
  final TxSession transaction;
  final SuiteProductPrincipal principal;
  final FunctionRepositoryImpl _repository;

  Future<FunctionModel?> get(String id) async {
    final rows = await transaction.execute(
      Sql.named(
        '''SELECT id FROM functions
        WHERE id=@id AND tenant_id=@tenant AND project_id=@project FOR UPDATE''',
      ),
      parameters: {
        'id': id,
        'tenant': principal.tenantId,
        'project': principal.projectId,
      },
    );
    if (rows.isEmpty) return null;
    return _repository.getById(id);
  }

  Future<List<FunctionModel>> list() async {
    final functions = await _repository.listByProject(principal.projectId);
    if (functions.any((f) => f.tenantId != principal.tenantId))
      throw SuiteAccessDenied();
    return functions;
  }

  /// Bounded list metadata; source files are loaded only for an individual
  /// function. A large draft must not prevent opening the workspace list.
  Future<List<Map<String, Object?>>> listSummaries({String? after}) async {
    final rows = await transaction.execute(
      Sql.named('''
      SELECT id,name,status,runtime,created_at,updated_at FROM functions
      WHERE tenant_id=@tenant AND project_id=@project AND (@after::text IS NULL OR id>@after)
      ORDER BY id LIMIT 51
    '''),
      parameters: {
        'tenant': principal.tenantId,
        'project': principal.projectId,
        'after': after,
      },
    );
    return rows
        .map(
          (row) => row.toColumnMap().map(
            (key, value) => MapEntry(
              key,
              value is DateTime ? value.toUtc().toIso8601String() : value,
            ),
          ),
        )
        .toList();
  }

  void _canWrite() {
    if (!['owner', 'admin'].contains(principal.role)) throw SuiteAccessDenied();
  }

  void _draft(FunctionModel function) {
    if (function.tenantId != principal.tenantId ||
        function.projectId != principal.projectId)
      throw SuiteAccessDenied();
    if (function.status != 'draft' ||
        function.endpoint != null ||
        function.isDefault ||
        function.latestDeploymentId != null)
      throw SuiteFunctionConflict();
  }

  Future<void> _editable(FunctionModel existing) async {
    _draft(existing);
    final deployments = await transaction.execute(
      Sql.named(
        '''SELECT 1 FROM deployments WHERE function_id=@id AND project_id=@project
        AND status IN ('queued','artifact_staged','running','building','pushing','deploying','succeeded') LIMIT 1''',
      ),
      parameters: {'id': existing.id, 'project': principal.projectId},
    );
    if (deployments.isNotEmpty) throw SuiteFunctionConflict();
  }

  Future<FunctionModel> create(FunctionModel function) async {
    _canWrite();
    _draft(function);
    return _repository.create(function);
  }

  Future<FunctionModel?> update(FunctionModel function) async {
    _canWrite();
    _draft(function);
    final existing = await get(function.id);
    if (existing == null) return null;
    await _editable(existing);
    return _repository.update(function);
  }

  Future<bool> delete(String id) async {
    _canWrite();
    final existing = await get(id);
    if (existing == null) return false;
    await _editable(existing);
    return _repository.delete(id);
  }

  /// Count complete native records, including metadata, for this tenant.
  /// Used inside the shared journal TX before and after a managed operation.
  Future<int> storedBytes() async =>
      (await transaction.execute(
            Sql.named(
              'SELECT coalesce(sum(octet_length(to_jsonb(f)::text)),0)::bigint FROM functions f WHERE tenant_id=@tenant',
            ),
            parameters: {'tenant': principal.tenantId},
          )).single.single
          as int;
}
