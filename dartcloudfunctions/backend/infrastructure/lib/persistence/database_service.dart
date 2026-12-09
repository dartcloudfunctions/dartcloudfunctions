import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';

class DatabaseService {
  /// Gets all function templates with proper connection handling
  static Future<List<Map<String, dynamic>>> getFunctionTemplates() async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();

    try {
      final results = await connection.execute(
        'SELECT * FROM function_templates',
      );
      return _convertResults(results);
    } catch (e) {
      print('Error fetching function templates: $e');
      rethrow;
    }
  }

  /// Gets all event templates with proper connection handling
  static Future<List<Map<String, dynamic>>> getEventTemplates() async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();
    try {
      final results = await connection.execute('SELECT * FROM event_templates');
      return _convertResults(results);
    } catch (e) {
      print('Error fetching event templates: $e');
      rethrow;
    }
  }

  /// Gets all integration templates with proper connection handling
  static Future<List<Map<String, dynamic>>> getIntegrationTemplates() async {
    final config = await AppConfiguration.fromEnvironment();
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();
    try {
      final results = await connection.execute(
        'SELECT * FROM integration_templates',
      );
      // Log the raw result for debugging
      print('Query Result: $results');
      // Log the raw result for debugging

      return _convertResults(results);
    } catch (e) {
      print('Error fetching integration templates: $e');
      rethrow;
    }
  }

  /// Converts query results to List<Map> for easier consumption
  static List<Map<String, dynamic>> _convertResults(
    List<List<dynamic>> results,
  ) {
    return results.map((row) {
      // Explicitly map columns to field names
      final map = <String, dynamic>{
        'id': row[0], // Assuming the first column is 'id'
        'name': row[1], // Assuming the second column is 'name'
        'description': row[2], // Assuming the third column is 'description'
        'code': row[3], // Assuming the fourth column is 'code'
      };
      print('Query Result:1 ${row[0]}');
      // Log the raw result for debugging

      return map;
    }).toList();
  }
}
