import 'dart:convert';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';

class _Service implements FunctionService {
  final FunctionModel? stored;
  FunctionModel? updated;
  int reads = 0;
  _Service(this.stored);
  @override
  Future<FunctionModel?> getFunctionById(String id) async {
    reads++;
    return stored;
  }

  @override
  Future<String> resolveRuntime(String? value) async => '3.12.2';
  @override
  Future<String> resolveStoredRuntime(String? value) async => '3.12.2';
  @override
  Future<FunctionModel> updateFunction(FunctionModel value) async {
    updated = value;
    return value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected service effect');
}

class _Uploads implements FileUploadService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected upload');
}

class _Pool implements PostgresPool {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected SQL');
}

class _Notifications implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected notification');
}

FunctionModel _record(String tenant) => FunctionModel(
  id: 'fixture-function',
  projectId: 'fixture-project',
  tenantId: tenant,
  name: 'fixture',
  description: 'synthetic',
  lastChangeBy: 'fixture-owner',
  accessManagement: 'private',
  codeFile: 'original code',
  pubspecYamlFile: 'name: fixture',
  dockerFile: 'FROM dart:3.12',
  status: 'draft',
  runtime: '3.12.2',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);
Request _request(String? tenant, Map<String, Object?> body) => Request(
  'PUT',
  Uri.parse('http://localhost/functions/update'),
  body: jsonEncode(body),
  context: {
    'user': {
      'uid': 'fixture-owner',
      'displayName': 'fixture-owner',
      'role': 'owner',
      if (tenant != null) 'tenant_id': tenant,
    },
  },
);

void main() {
  test('own tenant saves the current function', () async {
    final service = _Service(_record('tenant-a'));
    final response =
        await FunctionController(
          service,
          _Uploads(),
          _Pool(),
          _Notifications(),
        ).updateFunction(
          _request('tenant-a', {
            'id': 'fixture-function',
            'code_file': 'new Dart code',
          }),
        );
    expect(response.statusCode, 200);
    expect(service.updated?.codeFile, 'new Dart code');
    expect(service.updated?.tenantId, 'tenant-a');
  });
  for (final forgedBody in [false, true]) {
    test(
      'foreign function denied${forgedBody ? ' despite body tenant claim' : ''}',
      () async {
        final service = _Service(_record('tenant-b'));
        final response =
            await FunctionController(
              service,
              _Uploads(),
              _Pool(),
              _Notifications(),
            ).updateFunction(
              _request('tenant-a', {
                'id': 'fixture-function',
                if (forgedBody) 'tenant_id': 'tenant-b',
                'code_file': 'new Dart code',
              }),
            );
        expect(response.statusCode, 404);
        expect(service.updated, isNull);
      },
    );
  }
  test(
    'missing canonical membership denies before any record lookup',
    () async {
      final service = _Service(_record('tenant-a'));
      final response = await FunctionController(
        service,
        _Uploads(),
        _Pool(),
        _Notifications(),
      ).updateFunction(_request(null, {'id': 'fixture-function'}));
      expect(response.statusCode, 403);
      expect(service.reads, 0);
      expect(service.updated, isNull);
    },
  );
  test('absent function remains not found', () async {
    final service = _Service(null);
    final response = await FunctionController(
      service,
      _Uploads(),
      _Pool(),
      _Notifications(),
    ).updateFunction(_request('tenant-a', {'id': 'fixture-function'}));
    expect(response.statusCode, 404);
    expect(service.updated, isNull);
  });
  test('client project field cannot replace the stored binding', () async {
    final service = _Service(_record('tenant-a'));
    final response =
        await FunctionController(
          service,
          _Uploads(),
          _Pool(),
          _Notifications(),
        ).updateFunction(
          _request('tenant-a', {
            'id': 'fixture-function',
            'project_id': 'foreign-project',
          }),
        );
    expect(response.statusCode, 200);
    expect(service.updated?.projectId, 'fixture-project');
  });
}
