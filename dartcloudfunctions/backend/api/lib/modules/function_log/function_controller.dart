import 'dart:convert';
import 'package:dartcloudfunctions_api/config/app_config.dart';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';

import 'package:ds_shelf/ds_shelf.dart';
// or wherever your DB is

Future<Response> getFunctionStatusSummary(Request request) async {
  final config = await AppConfiguration.fromEnvironment();
  try {
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();
    ;

    final result = await connection.execute('''
      SELECT
        COUNT(*) AS total_functions,
        COUNT(*) FILTER (WHERE is_deployed = TRUE) AS deployed_functions,
        COALESCE(SUM(invocation_count), 0) AS total_invocations,
        COALESCE(SUM(alert_count), 0) AS total_alerts_triggered
      FROM functions;
    ''');

    final row = result.first.toColumnMap();

    final response = {
      'totalFunctions': row['total_functions'],
      'deployedFunctions': row['deployed_functions'],
      'totalInvocations': row['total_invocations'],
      'alertsTriggered': row['total_alerts_triggered'],
    };

    return Response.ok(
      jsonEncode(response),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    print('Error getting function status summary: $e');
    return Response.internalServerError(body: 'Error fetching summary');
  }
}

Future<Response> getFunctionsByDeploymentStatus(Request request) async {
  final config = await AppConfiguration.fromEnvironment();
  try {
    final dbPool = PostgresPool.shared(config);
    final connection = await dbPool.getAppConnection();
    ;

    final result = await connection.execute('''
      SELECT id, function_name, function_description, is_deployed, created_at
      FROM functions
      ORDER BY created_at DESC;
    ''');

    final deployedFunctions = <Map<String, dynamic>>[];
    final draftFunctions = <Map<String, dynamic>>[];

    for (final row in result) {
      final function = {
        'id': row[0].toString(),
        'name': row[1],
        'description': row[2],
        'isDeployed': row[3],
        'createdAt': (row[4] as DateTime?)?.toIso8601String(),
      };

      if (row[3] == true) {
        deployedFunctions.add(function);
      } else {
        draftFunctions.add(function);
      }
    }

    final response = {
      'deployedFunctions': deployedFunctions,
      'draftFunctions': draftFunctions,
    };

    return Response.ok(
      jsonEncode(response),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    print('Error fetching functions: $e');
    return Response.internalServerError(body: 'Error fetching functions');
  }
}
