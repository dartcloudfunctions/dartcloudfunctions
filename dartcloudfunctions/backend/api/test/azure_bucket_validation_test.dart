import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/integration/integration_service.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/azure_provisioning_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:test/test.dart';

void main() {
  group('Bucket config summary', () {
    test('returns configured GCP bucket details when saved', () async {
      final repository = _FakeProjectIntegrationRepository([
        _gcpIntegration().copyWith(
          config: {
            ...?_gcpIntegration().config,
            'bucket_name': 'dcf-gcs-bucket',
            'region': 'us-central1',
            'artifact_repository': 'dcf-repo',
            'runtime_target': 'cloud_run',
            'service_name': 'dartcloudfunctions-test',
            'namespace': 'default',
          },
        ),
      ]);
      final service = IntegrationService(
        repository: repository,
        encryption: CredentialEncryption('test-secret'),
        azureProvisioning: AzureProvisioningService(
          repository: repository,
          azureTokenService: _FakeAzureEntraTokenService(),
        ),
        azureTokenService: _FakeAzureEntraTokenService(),
        httpClient: _FakeHttpClient((request) async {
          throw StateError('Unexpected request: ${request.url}');
        }),
      );

      final summary = await service.getBucketConfig('project-123', 'gcp');

      expect(summary.configured, isTrue);
      expect(summary.bucketName, 'dcf-gcs-bucket');
      expect(summary.region, 'us-central1');
      expect(summary.artifactRepository, 'dcf-repo');
      expect(summary.runtimeTarget, 'cloud_run');
      expect(summary.serviceName, 'dartcloudfunctions-test');
      expect(summary.namespace, 'default');
      expect(summary.storageAccountName, isNull);
    });

    test('saves GCP bucket deployment config fields', () async {
      final repository = _FakeProjectIntegrationRepository([_gcpIntegration()]);
      final service = IntegrationService(
        repository: repository,
        encryption: CredentialEncryption('test-secret'),
        azureProvisioning: AzureProvisioningService(
          repository: repository,
          azureTokenService: _FakeAzureEntraTokenService(),
        ),
        azureTokenService: _FakeAzureEntraTokenService(),
        httpClient: _FakeHttpClient((request) async {
          throw StateError('Unexpected request: ${request.url}');
        }),
      );

      final updated = await service.saveBucketConfig(
        'project-123',
        'gcp',
        'dcf-gcs-bucket',
        region: 'us-central1',
        artifactRepository: 'customer-dcf-repo',
        runtimeTarget: 'cloud_run',
        serviceName: 'dartcloudfunctions-test',
        namespace: 'default',
      );

      expect(updated.config?['bucket_name'], 'dcf-gcs-bucket');
      expect(updated.config?['region'], 'us-central1');
      expect(updated.config?['artifact_repository'], 'customer-dcf-repo');
      expect(updated.config?['runtime_target'], 'cloud_run');
      expect(updated.config?['service_name'], 'dartcloudfunctions-test');
      expect(updated.config?['namespace'], 'default');
      expect(
        repository.updatedIntegration?.config?['artifact_repository'],
        'customer-dcf-repo',
      );
    });

    test('returns configured=false when no GCP bucket is saved', () async {
      final repository = _FakeProjectIntegrationRepository([_gcpIntegration()]);
      final service = IntegrationService(
        repository: repository,
        encryption: CredentialEncryption('test-secret'),
        azureProvisioning: AzureProvisioningService(
          repository: repository,
          azureTokenService: _FakeAzureEntraTokenService(),
        ),
        azureTokenService: _FakeAzureEntraTokenService(),
        httpClient: _FakeHttpClient((request) async {
          throw StateError('Unexpected request: ${request.url}');
        }),
      );

      final summary = await service.getBucketConfig('project-123', 'gcp');

      expect(summary.configured, isFalse);
      expect(summary.bucketName, isNull);
      expect(summary.namespace, 'default');
      expect(summary.storageAccountName, isNull);
    });
  });

  group('Azure bucket validation', () {
    late _FakeProjectIntegrationRepository repository;
    late IntegrationService service;

    setUp(() {
      repository = _FakeProjectIntegrationRepository([_azureIntegration()]);
      service = IntegrationService(
        repository: repository,
        encryption: CredentialEncryption('test-secret'),
        azureProvisioning: AzureProvisioningService(
          repository: repository,
          azureTokenService: _FakeAzureEntraTokenService(),
        ),
        azureTokenService: _FakeAzureEntraTokenService(),
        httpClient: _FakeHttpClient((request) async {
          final url = request.url.toString();

          if (url.contains(
            '/providers/Microsoft.Storage/storageAccounts?api-version=2023-01-01',
          )) {
            return http.Response(
              jsonEncode({
                'value': [
                  {'name': 'dcfstorage12345', 'location': 'eastus'},
                ],
              }),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }

          if (url.contains(
            '/storageAccounts/dcfstorage12345/blobServices/default/containers/missing-container',
          )) {
            return http.Response('', 404);
          }

          if (url.contains(
            '/storageAccounts/dcfstorage12345/blobServices/default/containers/existing-container',
          )) {
            return http.Response(
              jsonEncode({'name': 'existing-container'}),
              200,
              headers: const {'content-type': 'application/json'},
            );
          }

          if (url ==
              'https://dcfstorage12345.blob.core.windows.net/existing-container?restype=container') {
            expect(request.headers['Authorization'], 'Bearer storage-token');
            return http.Response('', 200);
          }

          throw StateError('Unexpected request: $url');
        }),
      );
    });

    test(
      'returns exists=false and accessible=false for a missing Azure container',
      () async {
        final result = await service.checkBucket(
          'project-123',
          'azure',
          'missing-container',
        );

        expect(result.exists, isFalse);
        expect(result.accessible, isFalse);
        expect(result.message, contains('does not exist'));
      },
    );

    test(
      'does not save an Azure container unless validation succeeds',
      () async {
        await expectLater(
          () => service.saveBucketConfig(
            'project-123',
            'azure',
            'missing-container',
          ),
          throwsA(
            isA<Exception>().having(
              (error) => error.toString(),
              'message',
              contains('does not exist'),
            ),
          ),
        );

        expect(repository.updatedIntegration, isNull);
      },
    );

    test(
      'saves a validated Azure container and persists the storage account',
      () async {
        final updated = await service.saveBucketConfig(
          'project-123',
          'azure',
          'existing-container',
        );

        expect(updated.config?['bucket_name'], 'existing-container');
        expect(updated.config?['storage_account_name'], 'dcfstorage12345');
        expect(
          repository.updatedIntegration?.config?['bucket_name'],
          'existing-container',
        );
      },
    );

    test('returns configured Azure bucket details when saved', () async {
      repository = _FakeProjectIntegrationRepository([
        _azureIntegration().copyWith(
          config: {
            ...?_azureIntegration().config,
            'bucket_name': 'existing-container',
            'storage_account_name': 'dcfstorage12345',
          },
        ),
      ]);
      service = IntegrationService(
        repository: repository,
        encryption: CredentialEncryption('test-secret'),
        azureProvisioning: AzureProvisioningService(
          repository: repository,
          azureTokenService: _FakeAzureEntraTokenService(),
        ),
        azureTokenService: _FakeAzureEntraTokenService(),
        httpClient: _FakeHttpClient((request) async {
          throw StateError('Unexpected request: ${request.url}');
        }),
      );

      final summary = await service.getBucketConfig('project-123', 'azure');

      expect(summary.configured, isTrue);
      expect(summary.bucketName, 'existing-container');
      expect(summary.storageAccountName, 'dcfstorage12345');
    });

    test('returns configured=false when no Azure bucket is saved', () async {
      final summary = await service.getBucketConfig('project-123', 'azure');

      expect(summary.configured, isFalse);
      expect(summary.bucketName, isNull);
      expect(summary.storageAccountName, isNull);
    });
  });
}

Integration _azureIntegration() {
  final now = DateTime.utc(2026, 4, 10);
  return Integration(
    id: 1,
    projectId: 'project-123',
    provider: 'azure',
    accountIdentifier: 'sub-123',
    config: {
      'tenant_id': 'tenant-123',
      'subscription_id': 'sub-123',
      'resource_group': 'dartcloudfunctions',
      'client_id': 'client-123',
      'auth_type': 'workload_identity_federation',
    },
    status: 'connected',
    createdAt: now,
    updatedAt: now,
  );
}

Integration _gcpIntegration() {
  final now = DateTime.utc(2026, 4, 10);
  return Integration(
    id: 2,
    projectId: 'project-123',
    provider: 'gcp',
    accountIdentifier: 'dcf-service@customer-project.iam.gserviceaccount.com',
    config: {
      'project_id': 'customer-project',
      'service_account_email':
          'dcf-service@customer-project.iam.gserviceaccount.com',
      'workload_identity_project_number': '123456789012',
      'workload_identity_pool': 'dcf-gke-pool',
      'workload_identity_provider': 'dcf-gke-provider',
      'auth_type': 'workload_identity_federation',
    },
    status: 'connected',
    createdAt: now,
    updatedAt: now,
  );
}

final class _FakeProjectIntegrationRepository
    implements ProjectIntegrationRepository {
  _FakeProjectIntegrationRepository(List<Integration> integrations)
    : _integrations = integrations;

  final List<Integration> _integrations;
  Integration? updatedIntegration;

  @override
  Future<Integration> createIntegration(Integration integration) async {
    _integrations.add(integration);
    return integration;
  }

  @override
  Future<List<Integration>> getIntegrationsByProject(String projectId) async {
    return _integrations.where((item) => item.projectId == projectId).toList();
  }

  @override
  Future<Integration> updateIntegration(Integration integration) async {
    updatedIntegration = integration;
    final index = _integrations.indexWhere((item) => item.id == integration.id);
    if (index >= 0) {
      _integrations[index] = integration;
    }
    return integration;
  }
}

final class _FakeAzureEntraTokenService extends AzureEntraTokenService {
  _FakeAzureEntraTokenService();

  @override
  Future<String> resolveFederatedToken({String? overrideToken}) async {
    return 'federated-token';
  }

  @override
  Future<String> acquireTokenWithAssertion({
    required String tenantId,
    required String clientId,
    String? clientAssertion,
    required List<String> scopes,
    String clientAssertionType =
        AzureEntraTokenService.defaultClientAssertionType,
  }) async {
    if (scopes.contains(AzureEntraTokenService.storageScope)) {
      return 'storage-token';
    }
    return 'arm-token';
  }
}

final class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([response.bodyBytes]),
      response.statusCode,
      headers: response.headers,
      request: request,
      reasonPhrase: response.reasonPhrase,
    );
  }
}
