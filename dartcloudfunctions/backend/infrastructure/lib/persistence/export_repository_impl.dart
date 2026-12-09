import 'dart:convert';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/export_settings.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class PostgresExportRepository implements ExportRepository {
  final PostgresPool _dbPool;

  PostgresExportRepository(this._dbPool);

  @override
  Future<List<int>> generateExportFile(
    ExportSettings settings,
    String tenantId,
  ) async {
    final Map<String, dynamic> exportData = {};

    // --- 1. Fetch Functions (Filtered by TENANT) ---
    if (settings.includeFunctions) {
      try {
        final functions = await _dbPool.queryApp(
          'SELECT * FROM functions WHERE tenant_id = @tid', // <--- Filter by Tenant
          substitutionValues: {'tid': tenantId},
          maxRetries: 3,
        );
        exportData['functions'] = functions;
      } catch (e) {
        print('Error fetching functions: $e');
        exportData['functions'] = {'error': 'Failed to fetch functions'};
      }
    }

    // --- 2. Fetch SDK Settings (Filtered by TENANT) ---
    if (settings.includeSdkSettings) {
      try {
        final sdkSettings = await _dbPool.queryApp(
          'SELECT * FROM sdk_settings WHERE tenant_id = @tid LIMIT 1', // <--- Filter by Tenant
          substitutionValues: {'tid': tenantId},
          maxRetries: 3,
        );
        exportData['sdk_settings'] = sdkSettings;
      } catch (e) {
        print('Error fetching SDK settings: $e');
      }
    }

    // --- 3. Fetch Users (All users in this Tenant) ---
    if (settings.includeUsers) {
      try {
        final users = await _dbPool.queryUser(
          'SELECT id, email, created_at FROM users WHERE tenant_id = @tid', // <--- Filter by Tenant
          substitutionValues: {'tid': tenantId},
          maxRetries: 3,
        );
        exportData['users'] = users;
      } catch (e) {
        print('Error fetching users: $e');
      }
    }

    // --- 4. Format Output ---
    if (settings.format == ExportFormat.csv) {
      return _convertToCsvManual(exportData);
    } else {
      return _convertToJson(exportData);
    }
  }

  // --- Helper Methods ---

  List<int> _convertToJson(Map<String, dynamic> data) {
    final encoder = JsonEncoder.withIndent('  ');
    return utf8.encode(encoder.convert(data));
  }

  List<int> _convertToCsvManual(Map<String, dynamic> data) {
    final StringBuffer buffer = StringBuffer();

    data.forEach((tableName, records) {
      if (records is List && records.isNotEmpty) {
        buffer.writeln('--- TABLE: $tableName ---');

        if (records.first is Map) {
          final headers = (records.first as Map).keys.toList();
          buffer.writeln(_rowToCsv(headers));
        }

        for (var row in records) {
          if (row is Map) {
            buffer.writeln(_rowToCsv(row.values.toList()));
          }
        }
        buffer.writeln();
      }
    });

    return utf8.encode(buffer.toString());
  }

  String _rowToCsv(List<dynamic> row) {
    return row
        .map((cell) {
          String value = cell == null ? '' : cell.toString();
          if (value.contains(',') ||
              value.contains('"') ||
              value.contains('\n')) {
            value = value.replaceAll('"', '""');
            return '"$value"';
          }
          return value;
        })
        .join(',');
  }
}
