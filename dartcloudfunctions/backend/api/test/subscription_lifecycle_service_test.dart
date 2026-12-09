import 'package:dartcloudfunctions_api/modules/billing/subscription_lifecycle_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:test/test.dart';

void main() {
  group('BillingLifecycleService', () {
    test(
      'preview preserves defaults and proposes non-default draft cleanup',
      () async {
        final project = _project(id: 'project_1', isDefault: true);
        final functionRepo = _FakeFunctionRepository({
          'project_1': [
            _function(
              id: 'default_fn',
              projectId: 'project_1',
              status: 'draft',
              isDefault: true,
              createdAt: DateTime.parse('2026-04-01T00:00:00Z'),
            ),
            _function(
              id: 'old_draft',
              projectId: 'project_1',
              status: 'draft',
              createdAt: DateTime.parse('2026-04-02T00:00:00Z'),
            ),
            _function(
              id: 'new_draft',
              projectId: 'project_1',
              status: 'draft',
              createdAt: DateTime.parse('2026-04-03T00:00:00Z'),
            ),
          ],
        });
        final service = _service(
          projects: [project],
          functionRepo: functionRepo,
          limits: {'limits.project.max_functions': 2},
        );

        final preview = await service.buildDowngradePreview(
          tenantId: 'tenant_1',
          targetPlan: 'sandbox',
        );

        final removals = preview['draftFunctionsToRemove'] as List<dynamic>;
        expect(removals.map((item) => item['id']), ['old_draft']);
        expect(preview['requiresSelection'], isFalse);
        expect(preview['canEnforce'], isTrue);
      },
    );

    test(
      'enforcement deletes only confirmed non-default draft functions',
      () async {
        final functionRepo = _FakeFunctionRepository({
          'project_1': [
            _function(
              id: 'default_fn',
              projectId: 'project_1',
              status: 'draft',
              isDefault: true,
              createdAt: DateTime.parse('2026-04-01T00:00:00Z'),
            ),
            _function(
              id: 'remove_me',
              projectId: 'project_1',
              status: 'saved',
              createdAt: DateTime.parse('2026-04-02T00:00:00Z'),
            ),
          ],
        });
        final service = _service(
          projects: [_project(id: 'project_1', isDefault: true)],
          functionRepo: functionRepo,
          limits: {'limits.project.max_functions': 1},
        );

        final result = await service.enforceConfirmedDowngrade(
          tenantId: 'tenant_1',
          targetPlan: 'sandbox',
        );

        expect(result['success'], isTrue);
        expect(result['removedDraftFunctionIds'], ['remove_me']);
        expect(functionRepo.deletedIds, ['remove_me']);
        expect(functionRepo.remainingIds, contains('default_fn'));
      },
    );

    test(
      'enforcement requires selection when active functions exceed limit',
      () async {
        final functionRepo = _FakeFunctionRepository({
          'project_1': [
            _function(
              id: 'default_fn',
              projectId: 'project_1',
              status: 'healthy',
              isDefault: true,
              createdAt: DateTime.parse('2026-04-01T00:00:00Z'),
            ),
            _function(
              id: 'active_fn',
              projectId: 'project_1',
              status: 'healthy',
              endpoint: 'https://example.com',
              createdAt: DateTime.parse('2026-04-02T00:00:00Z'),
            ),
          ],
        });
        final service = _service(
          projects: [_project(id: 'project_1', isDefault: true)],
          functionRepo: functionRepo,
          limits: {'limits.project.max_functions': 1},
        );

        final result = await service.enforceConfirmedDowngrade(
          tenantId: 'tenant_1',
          targetPlan: 'sandbox',
        );

        expect(result['success'], isFalse);
        expect(result['error'], 'DOWNGRADE_SELECTION_REQUIRED');
        expect(functionRepo.deletedIds, isEmpty);
      },
    );
  });
}

BillingLifecycleService _service({
  required List<ProjectModel> projects,
  required _FakeFunctionRepository functionRepo,
  Map<String, int> limits = const {},
}) {
  return BillingLifecycleService(
    projectRepository: _FakeProjectRepository(projects),
    functionRepository: functionRepo,
    limitResolver:
        (
          String flagKey, {
          required String tenantId,
          required String planType,
          Map<String, Object?>? contextAttributes,
          required int defaultValue,
        }) async {
          if (flagKey == 'limits.global.max_projects') {
            return limits[flagKey] ?? -1;
          }
          if (flagKey == 'limits.project.max_default_functions') {
            return limits[flagKey] ?? 1;
          }
          return limits[flagKey] ?? defaultValue;
        },
  );
}

class _FakeProjectRepository implements ProjectRepository {
  final List<ProjectModel> projects;

  _FakeProjectRepository(this.projects);

  @override
  Future<List<ProjectModel>> listProjects(String tenantId) async => projects;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFunctionRepository implements FunctionRepository {
  final Map<String, List<FunctionModel>> functionsByProject;
  final List<String> deletedIds = [];

  _FakeFunctionRepository(this.functionsByProject);

  List<String> get remainingIds => functionsByProject.values
      .expand((functions) => functions)
      .map((function) => function.id)
      .toList();

  @override
  Future<List<FunctionModel>> listByProject(String projectId) async {
    return [...?functionsByProject[projectId]];
  }

  @override
  Future<bool> delete(String functionId) async {
    for (final entry in functionsByProject.entries) {
      final before = entry.value.length;
      entry.value.removeWhere((function) => function.id == functionId);
      if (entry.value.length != before) {
        deletedIds.add(functionId);
        return true;
      }
    }
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProjectModel _project({required String id, required bool isDefault}) {
  final now = DateTime.parse('2026-04-01T00:00:00Z');
  return ProjectModel(
    id: id,
    organizationName: 'Aortem',
    projectName: id,
    isDefault: isDefault,
    createdAt: now,
    updatedAt: now,
  );
}

FunctionModel _function({
  required String id,
  required String projectId,
  required String status,
  required DateTime createdAt,
  bool isDefault = false,
  String? endpoint,
}) {
  return FunctionModel(
    id: id,
    projectId: projectId,
    tenantId: 'tenant_1',
    name: id,
    description: '',
    lastChangeBy: 'tester',
    accessManagement: 'private',
    codeFile: '',
    pubspecYamlFile: '',
    dockerFile: '',
    status: status,
    endpoint: endpoint,
    isDefault: isDefault,
    createdAt: createdAt,
    updatedAt: createdAt,
  );
}
