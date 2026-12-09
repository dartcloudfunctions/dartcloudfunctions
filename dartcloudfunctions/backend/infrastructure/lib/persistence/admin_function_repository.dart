import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:postgres/postgres.dart';

class AdminFunctionRepository {
  /// 🔹 Get all functions (admin-level)
  Future<List<FunctionModel>> getAllFunctions() async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final conn = await dbPool.getAppConnection();

    final rs = await conn.execute(
      Sql.named("""
        SELECT f.*, u.name AS last_change_by
        FROM functions f
        LEFT JOIN users u ON f.last_change_by = u.id
        ORDER BY f.created_at DESC
      """),
    );

    return rs.map((r) => FunctionModel.fromJson(r.toColumnMap())).toList();
  }

  /// 🔹 Get functions filtered by status (deployed/draft/inactive)
  Future<List<FunctionModel>> getFunctionsByStatus(String status) async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final conn = await dbPool.getAppConnection();

    final rs = await conn.execute(
      Sql.named("""
        SELECT f.*, u.name AS last_change_by
        FROM functions f
        LEFT JOIN users u ON f.last_change_by = u.id
        WHERE f.status=@status
        ORDER BY f.created_at DESC
      """),
      parameters: {'status': status},
    );

    return rs.map((r) => FunctionModel.fromJson(r.toColumnMap())).toList();
  }
}
