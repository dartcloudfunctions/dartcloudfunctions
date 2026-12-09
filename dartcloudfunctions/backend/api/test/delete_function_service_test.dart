import 'dart:async';

import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_core/entities/dart_runtime_version.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:test/test.dart';

void main() {
  group('FunctionService.deleteFunctionForTenant', () {
    test('deletes an owned draft function', () async {
      final repository = _FakeFunctionRepository(
        functions: {
          'fn_1': _function(id: 'fn_1', tenantId: 'tenant_1', status: 'draft'),
        },
      );
      final service = _buildService(repository);

      final result = await service.deleteFunctionForTenant(
        functionId: 'fn_1',
        tenantId: 'tenant_1',
      );

      expect(result.success, isTrue);
      expect(result.statusCode, 200);
      expect(repository.functions.containsKey('fn_1'), isFalse);
    });

    test('runs cleanup callback before deleting the function row', () async {
      final repository = _FakeFunctionRepository(
        functions: {
          'fn_1': _function(id: 'fn_1', tenantId: 'tenant_1', status: 'draft'),
        },
      );
      final service = _buildService(repository);
      var cleanupCalled = false;

      final result = await service.deleteFunctionForTenant(
        functionId: 'fn_1',
        tenantId: 'tenant_1',
        onBeforeDelete: (function) async {
          cleanupCalled = true;
          expect(repository.functions.containsKey(function.id), isTrue);
        },
      );

      expect(result.success, isTrue);
      expect(cleanupCalled, isTrue);
      expect(repository.functions.containsKey('fn_1'), isFalse);
    });

    test('rejects delete when tenant does not own the function', () async {
      final repository = _FakeFunctionRepository(
        functions: {
          'fn_1': _function(id: 'fn_1', tenantId: 'tenant_2', status: 'draft'),
        },
      );
      final service = _buildService(repository);

      final result = await service.deleteFunctionForTenant(
        functionId: 'fn_1',
        tenantId: 'tenant_1',
      );

      expect(result.success, isFalse);
      expect(result.statusCode, 403);
      expect(result.code, 'UNAUTHORIZED');
      expect(repository.functions.containsKey('fn_1'), isTrue);
    });

    test('rejects delete for deployed or active functions', () async {
      final repository = _FakeFunctionRepository(
        functions: {
          'fn_1': _function(
            id: 'fn_1',
            tenantId: 'tenant_1',
            status: 'healthy',
            endpoint: 'https://example.com/fn',
          ),
        },
      );
      final service = _buildService(repository);

      final result = await service.deleteFunctionForTenant(
        functionId: 'fn_1',
        tenantId: 'tenant_1',
      );

      expect(result.success, isFalse);
      expect(result.statusCode, 409);
      expect(result.code, 'FUNCTION_DELETE_CONFLICT');
      expect(repository.functions.containsKey('fn_1'), isTrue);
    });

    test('returns not found when the function is missing', () async {
      final service = _buildService(_FakeFunctionRepository(functions: {}));

      final result = await service.deleteFunctionForTenant(
        functionId: 'missing_fn',
        tenantId: 'tenant_1',
      );

      expect(result.success, isFalse);
      expect(result.statusCode, 404);
      expect(result.code, 'FUNCTION_NOT_FOUND');
    });
  });
}

FunctionService _buildService(_FakeFunctionRepository repository) {
  return FunctionService(
    repository,
    RuntimeVersionService(_FakeRuntimeRepository()),
  );
}

class _FakeFunctionRepository implements FunctionRepository {
  final Map<String, FunctionModel> functions;

  _FakeFunctionRepository({required this.functions});

  @override
  Future<FunctionModel?> getById(String functionId) async =>
      functions[functionId];

  @override
  Future<bool> delete(String functionId) async =>
      functions.remove(functionId) != null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRuntimeRepository implements DartRuntimeRepository {
  @override
  Future<List<DartRuntimeVersion>> getAll() async => [
    DartRuntimeVersion(
      id: 1,
      version: '3.11.0',
      status: 'active',
      isDefault: true,
      isSelectable: true,
      notes: 'Default runtime',
    ),
    DartRuntimeVersion(
      id: 2,
      version: '3.10.0',
      status: 'active',
      isDefault: false,
      isSelectable: true,
      notes: 'Common runtime',
    ),
    DartRuntimeVersion(
      id: 3,
      version: '3.9.0',
      status: 'deprecating',
      isDefault: false,
      isSelectable: true,
      notes: 'Deprecating runtime',
    ),
  ];
}

FunctionModel _function({
  required String id,
  required String tenantId,
  required String status,
  String? endpoint,
}) {
  final now = DateTime.parse('2026-04-11T12:00:00Z');
  return FunctionModel(
    id: id,
    projectId: 'project_1',
    tenantId: tenantId,
    name: 'Test Function',
    description: 'desc',
    lastChangeBy: 'tester',
    accessManagement: 'private',
    codeFile: 'void main() {}',
    pubspecYamlFile: 'name: test',
    dockerFile: 'FROM dart:stable',
    status: status,
    endpoint: endpoint,
    triggerType: 'private',
    runtime: '3.11.0',
    createdAt: now,
    updatedAt: now,
  );
}
