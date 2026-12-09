import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/dart_runtime_version.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class DartRuntimeRepositoryImpl implements DartRuntimeRepository {
  final PostgresPool _pool;

  DartRuntimeRepositoryImpl(this._pool);

  @override
  Future<List<DartRuntimeVersion>> getAll() async {
    final connection = await _pool.getAppConnection();

    try {
      final results = await connection.execute('''
        SELECT
          id,
          version,
          status,
          is_default,
          is_selectable,
          notes,
          released_at,
          deprecation_announced_at,
          block_new_deploys_after,
          disable_execution_after
        FROM public.dart_runtime_versions
        ORDER BY created_at DESC, id DESC
        ''');

      return results.map((row) {
        final map = row.toColumnMap();
        return DartRuntimeVersion(
          id: map['id'] as int,
          version: map['version'] as String,
          status: map['status'] as String? ?? 'active',
          isDefault: map['is_default'] as bool? ?? false,
          isSelectable: map['is_selectable'] as bool? ?? true,
          notes: map['notes'] as String? ?? '',
          releasedAt: map['released_at'] as DateTime?,
          deprecationAnnouncedAt:
              map['deprecation_announced_at'] as DateTime?,
          blockNewDeploysAfter:
              map['block_new_deploys_after'] as DateTime?,
          disableExecutionAfter:
              map['disable_execution_after'] as DateTime?,
        );
      }).toList();
    } finally {
      await connection.close();
    }
  }
}
