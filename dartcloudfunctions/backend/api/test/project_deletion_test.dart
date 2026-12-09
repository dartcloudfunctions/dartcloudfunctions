import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/project/project_controller.dart';
import 'package:dartcloudfunctions_api/modules/project/project_service.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('project deletion policy', () {
    test('returns 404 for a missing or cross-tenant project', () async {
      final response = await _request(
        _FakeProjectRepository(
          onDelete: (_) => const ProjectDeletionResult(
            outcome: ProjectDeletionOutcome.notFound,
          ),
        ),
      );

      expect(response.statusCode, 404);
      expect((await _body(response))['error']['code'], 'PROJECT_NOT_FOUND');
    });

    test(
      'returns 409 and preserves a project that still has functions',
      () async {
        final response = await _request(
          _FakeProjectRepository(
            onDelete: (_) => const ProjectDeletionResult(
              outcome: ProjectDeletionOutcome.blockedByFunctions,
              functionCount: 2,
            ),
          ),
        );
        final body = await _body(response);

        expect(response.statusCode, 409);
        expect(body['error']['code'], 'PROJECT_HAS_FUNCTIONS');
        expect(body['error']['function_count'], 2);
        expect(body['error']['message'], contains('undeploy and delete'));
      },
    );

    test('requires a second confirmation when integrations exist', () async {
      final repository = _FakeProjectRepository(
        onDelete: (confirmed) => confirmed
            ? const ProjectDeletionResult(
                outcome: ProjectDeletionOutcome.deleted,
                deletedIntegrationCount: 2,
                deletedDeploymentCount: 1,
                deletedOAuthClientCount: 1,
              )
            : const ProjectDeletionResult(
                outcome: ProjectDeletionOutcome.integrationConfirmationRequired,
                integrationCount: 2,
                integrationProviders: ['azure', 'gcp'],
              ),
      );

      final warningResponse = await _request(repository);
      final warningBody = await _body(warningResponse);
      expect(warningResponse.statusCode, 409);
      expect(
        warningBody['error']['code'],
        'PROJECT_INTEGRATIONS_CONFIRMATION_REQUIRED',
      );
      expect(warningBody['error']['providers'], ['azure', 'gcp']);

      final deletedResponse = await _request(
        repository,
        confirmIntegrationRemoval: true,
      );
      final deletedBody = await _body(deletedResponse);
      expect(deletedResponse.statusCode, 200);
      expect(deletedBody['data']['deleted_id'], 'project-1');
      expect(deletedBody['data']['deleted_integrations'], 2);
      expect(repository.lastConfirmation, isTrue);
    });

    test('returns a named 400 for invalid JSON or a blank id', () async {
      final repository = _FakeProjectRepository(
        onDelete: (_) => const ProjectDeletionResult(
          outcome: ProjectDeletionOutcome.deleted,
        ),
      );

      final malformed = await _request(repository, rawBody: '{');
      expect(malformed.statusCode, 400);
      expect((await _body(malformed))['error']['code'], 'INVALID_PROJECT_ID');

      final blank = await _request(repository, projectId: '   ');
      expect(blank.statusCode, 400);
      expect((await _body(blank))['error']['code'], 'INVALID_PROJECT_ID');
    });

    test('redacts database failures from the API response', () async {
      final response = await _request(
        _FakeProjectRepository(
          onDelete: (_) => throw Exception('database-password-in-error'),
        ),
      );
      final body = await _body(response);

      expect(response.statusCode, 500);
      expect(body['error']['code'], 'DELETE_FAILED');
      expect(jsonEncode(body), isNot(contains('database-password-in-error')));
    });
  });
}

Future<Response> _request(
  _FakeProjectRepository repository, {
  String projectId = 'project-1',
  bool confirmIntegrationRemoval = false,
  String? rawBody,
}) {
  final controller = ProjectController(ProjectService(repository));
  return controller.deleteProject(
    Request(
      'DELETE',
      Uri.parse('https://api.test/api/v1/delete-project'),
      body:
          rawBody ??
          jsonEncode({
            'project_id': projectId,
            'confirm_integration_removal': confirmIntegrationRemoval,
          }),
      context: {
        'user': {'uid': 'user-1', 'tenant_id': 'tenant-1'},
      },
    ),
  );
}

Future<Map<String, dynamic>> _body(Response response) async =>
    jsonDecode(await response.readAsString()) as Map<String, dynamic>;

class _FakeProjectRepository implements ProjectRepository {
  final ProjectDeletionResult Function(bool confirmed) onDelete;
  bool? lastConfirmation;

  _FakeProjectRepository({required this.onDelete});

  @override
  Future<ProjectDeletionResult> deleteProject({
    required String tenantId,
    required String projectId,
    bool confirmIntegrationRemoval = false,
  }) async {
    expect(tenantId, 'tenant-1');
    expect(projectId, 'project-1');
    lastConfirmation = confirmIntegrationRemoval;
    return onDelete(confirmIntegrationRemoval);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
