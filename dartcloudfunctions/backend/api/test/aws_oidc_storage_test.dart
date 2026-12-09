import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_service.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/azure_provisioning_service.dart';
import 'package:dartcloudfunctions_core/services/gcp_storage_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:test/test.dart';

void main() {
  group('AWS OIDC storage integration', () {
    test('checks S3 bucket access with temporary OIDC credentials', () async {
      final tokenFile = await _writeTokenFile();
      addTearDown(() async {
        if (await tokenFile.exists()) await tokenFile.delete();
      });

      final repository = _FakeProjectIntegrationRepository([
        _awsIntegration(tokenPath: tokenFile.path),
      ]);
      final client = _FakeAwsHttpClient();
      final service = _buildIntegrationService(repository, client);

      final result = await service.checkBucket(
        'project-123',
        'aws',
        'dcf-artifacts',
      );

      expect(result.exists, isTrue);
      expect(result.accessible, isTrue);
      expect(result.region, 'us-east-1');
      expect(client.s3Requests.single.method, 'HEAD');
      expect(
        client.s3Requests.single.headers['x-amz-security-token'],
        'session-token',
      );
      expect(
        client.s3Requests.single.headers[HttpHeaders.authorizationHeader],
        contains('Credential=ASIAOIDCTEST/'),
      );
    });

    test('validates before saving bucket and CodeBuild config', () async {
      final tokenFile = await _writeTokenFile();
      addTearDown(() async {
        if (await tokenFile.exists()) await tokenFile.delete();
      });

      final repository = _FakeProjectIntegrationRepository([
        _awsIntegration(tokenPath: tokenFile.path),
      ]);
      final service = _buildIntegrationService(
        repository,
        _FakeAwsHttpClient(),
      );

      final updated = await service.saveBucketConfig(
        'project-123',
        'aws',
        'dcf-artifacts',
        codebuildProject: 'dcf-lambda-build',
        ecrRepositoryUri:
            '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
        lambdaExecutionRoleArn:
            'arn:aws:iam::123456789012:role/lambda-execution-role',
      );

      expect(updated.config?['bucket_name'], 'dcf-artifacts');
      expect(updated.config?['codebuild_project'], 'dcf-lambda-build');
      expect(
        updated.config?['ecr_repository_uri'],
        '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
      );
      expect(
        updated.config?['lambda_execution_role_arn'],
        'arn:aws:iam::123456789012:role/lambda-execution-role',
      );
      expect(
        repository.updatedIntegration?.config?['bucket_name'],
        'dcf-artifacts',
      );
    });

    test(
      'returns saved AWS deployment config for frontend deployment flow',
      () async {
        final repository = _FakeProjectIntegrationRepository([
          _awsIntegration(
            tokenPath: 'test-token.jwt',
            config: {
              'bucket_name': 'dcf-aws-bucket-2',
              'codebuild_project': 'dcf-lambda-build',
              'ecr_repository_uri':
                  '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
              'lambda_execution_role_arn':
                  'arn:aws:iam::123456789012:role/lambda-execution-role',
            },
          ),
        ]);
        final service = _buildIntegrationService(
          repository,
          _FakeAwsHttpClient(),
        );

        final result = await service.getAwsIntegrationConfig('project-123');

        expect(result.configured, isTrue);
        expect(result.bucketName, 'dcf-aws-bucket-2');
        expect(result.region, 'us-east-1');
        expect(result.roleArn, 'arn:aws:iam::123456789012:role/dcf-gke-role');
        expect(result.codebuildProject, 'dcf-lambda-build');
        expect(
          result.ecrRepositoryUri,
          '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
        );
        expect(
          result.lambdaExecutionRoleArn,
          'arn:aws:iam::123456789012:role/lambda-execution-role',
        );
        expect(result.toJson(), {
          'configured': true,
          'bucketName': 'dcf-aws-bucket-2',
          'region': 'us-east-1',
          'roleArn': 'arn:aws:iam::123456789012:role/dcf-gke-role',
          'codebuildProject': 'dcf-lambda-build',
          'ecrRepositoryUri':
              '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
          'lambdaExecutionRoleArn':
              'arn:aws:iam::123456789012:role/lambda-execution-role',
        });
      },
    );

    test(
      'reports AWS deployment config incomplete without container runtime fields',
      () async {
        final repository = _FakeProjectIntegrationRepository([
          _awsIntegration(
            tokenPath: 'test-token.jwt',
            config: {
              'bucket_name': 'dcf-aws-bucket-2',
              'codebuild_project': 'dcf-lambda-build',
            },
          ),
        ]);
        final service = _buildIntegrationService(
          repository,
          _FakeAwsHttpClient(),
        );

        final result = await service.getAwsIntegrationConfig('project-123');

        expect(result.configured, isFalse);
        expect(result.bucketName, 'dcf-aws-bucket-2');
        expect(result.codebuildProject, 'dcf-lambda-build');
        expect(result.region, 'us-east-1');
        expect(result.roleArn, 'arn:aws:iam::123456789012:role/dcf-gke-role');
        expect(result.ecrRepositoryUri, isNull);
        expect(result.lambdaExecutionRoleArn, isNull);
      },
    );

    test('rejects legacy AWS static-key integration', () async {
      final service = _buildIntegrationService(
        _FakeProjectIntegrationRepository([]),
        _FakeAwsHttpClient(),
      );

      expect(
        () => service.integrateProject('project-123', 'aws', {
          'accessKeyId': 'AKIAEXAMPLESTATICKEY',
          'secretAccessKey': 'secret',
          'region': 'us-east-1',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('Legacy AWS static access key integrations are disabled'),
          ),
        ),
      );
    });

    test('uploads code to S3 with temporary OIDC credentials', () async {
      final tokenFile = await _writeTokenFile();
      addTearDown(() async {
        if (await tokenFile.exists()) await tokenFile.delete();
      });

      final repository = _FakeProjectIntegrationRepository([
        _awsIntegration(
          tokenPath: tokenFile.path,
          config: {'bucket_name': 'dcf-artifacts'},
        ),
      ]);
      final client = _FakeAwsHttpClient();
      final service = FileUploadService(
        _UnusedGcpStorageService(),
        repository,
        CredentialEncryption('test-secret'),
        _FakeAzureEntraTokenService(),
        httpClient: client,
      );

      final result = await service.uploadCodeFile(
        provider: 'aws',
        projectId: 'project-123',
        userId: 'user-123',
        fileName: 'main.dart',
        content: 'void main() => print("hello");',
      );

      expect(result['provider'], 'aws');
      expect(result['bucketName'], 'dcf-artifacts');
      expect(result['storagePath'], startsWith('s3://dcf-artifacts/projects/'));
      final put = client.s3Requests.singleWhere((request) {
        return request.method == 'PUT';
      });
      expect(put.headers['x-amz-security-token'], 'session-token');
      expect(
        put.headers[HttpHeaders.authorizationHeader],
        contains('Credential=ASIAOIDCTEST/'),
      );
    });
  });
}

IntegrationService _buildIntegrationService(
  _FakeProjectIntegrationRepository repository,
  http.Client client,
) {
  final azureTokenService = _FakeAzureEntraTokenService();
  return IntegrationService(
    repository: repository,
    encryption: CredentialEncryption('test-secret'),
    azureProvisioning: AzureProvisioningService(
      repository: repository,
      azureTokenService: azureTokenService,
    ),
    azureTokenService: azureTokenService,
    httpClient: client,
  );
}

Future<File> _writeTokenFile() async {
  final dir = await Directory.systemTemp.createTemp('dcf-aws-oidc-');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  final file = File('${dir.path}${Platform.pathSeparator}token.jwt');
  await file.writeAsString('projected-token');
  return file;
}

Integration _awsIntegration({
  required String tokenPath,
  Map<String, dynamic> config = const {},
}) {
  final now = DateTime.utc(2026, 1, 1);
  return Integration(
    id: 1,
    projectId: 'project-123',
    provider: 'aws',
    accountIdentifier: '123456789012',
    config: {
      'auth_type': 'oidc_web_identity',
      'role_arn': 'arn:aws:iam::123456789012:role/dcf-gke-role',
      'region': 'us-east-1',
      'oidc_token_path': tokenPath,
      'aws_account_id': '123456789012',
      ...config,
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
    return 'azure-token';
  }
}

final class _UnusedGcpStorageService implements GCPStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected GCPStorageService call: ${invocation.memberName}',
    );
  }
}

final class _CapturedRequest {
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;

  const _CapturedRequest({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
  });
}

final class _FakeAwsHttpClient extends http.BaseClient {
  final List<_CapturedRequest> s3Requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = utf8.decode(await request.finalize().toBytes());
    final captured = _CapturedRequest(
      method: request.method,
      url: request.url,
      headers: Map<String, String>.from(request.headers),
      body: body,
    );

    if (request.url.host == 'sts.us-east-1.amazonaws.com') {
      expect(request.method, 'POST');
      expect(body, contains('Action=AssumeRoleWithWebIdentity'));
      return _streamed(_stsResponseXml(), 200, request: request);
    }

    if (request.url.host == 'dcf-artifacts.s3.us-east-1.amazonaws.com') {
      s3Requests.add(captured);
      final statusCode = request.method == 'PUT' ? 200 : 200;
      return _streamed('', statusCode, request: request);
    }

    throw StateError('Unexpected request: ${request.method} ${request.url}');
  }

  http.StreamedResponse _streamed(
    String body,
    int statusCode, {
    required http.BaseRequest request,
  }) {
    final bytes = utf8.encode(body);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([bytes]),
      statusCode,
      request: request,
    );
  }
}

String _stsResponseXml() => '''
<AssumeRoleWithWebIdentityResponse>
  <AssumeRoleWithWebIdentityResult>
    <Credentials>
      <AccessKeyId>ASIAOIDCTEST</AccessKeyId>
      <SecretAccessKey>temporary-secret</SecretAccessKey>
      <SessionToken>session-token</SessionToken>
      <Expiration>2026-01-01T01:00:00Z</Expiration>
    </Credentials>
  </AssumeRoleWithWebIdentityResult>
</AssumeRoleWithWebIdentityResponse>
''';
