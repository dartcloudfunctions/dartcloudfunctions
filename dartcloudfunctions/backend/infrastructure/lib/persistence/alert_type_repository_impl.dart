import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';

import 'package:dartcloudfunctions_core/entities/alert_type.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class AlertTypeRepositoryImpl implements AlertTypeRepository {
  @override
  Future<List<AlertType>> getAll() async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();
    ;

    final results = await connection.execute(
      'SELECT id, type, description FROM alert_types',
    );

    return results.map((row) {
      final map = row.toColumnMap();
      return AlertType(
        id: map['id'] as int,
        type:
            map['type']
                as String, // 'type' is mapped to 'name' in the AlertType class
        description: map['description'] as String,
      );
    }).toList();
  }
}
