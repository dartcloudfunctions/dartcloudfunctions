import 'package:dartcloudfunctions_api/modules/integration/integration_validator.dart';
import 'package:test/test.dart';

void main() {
  group('IntegrationValidator Azure WIF validation', () {
    test('register requires clientId as GUID', () {
      expect(
        () => IntegrationValidator.validateAzureWifRegisterInput({
          'tenantId': '12345678-1234-1234-1234-123456789abc',
          'clientId': 'not-a-guid',
          'subscriptionId': '87654321-4321-4321-4321-cba987654321',
          'resourceGroupName': 'rg-dcf-prod',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('clientId'),
          ),
        ),
      );
    });

    test('verify accepts resolved clientId when present', () {
      expect(
        () => IntegrationValidator.validateAzureWifOnboardInput({
          'tenantId': '12345678-1234-1234-1234-123456789abc',
          'clientId': '22222222-2222-2222-2222-222222222222',
          'subscriptionId': '87654321-4321-4321-4321-cba987654321',
          'resourceGroupName': 'rg-dcf-prod',
          'dcfCorrelationId': '33333333-3333-3333-3333-333333333333',
        }),
        returnsNormally,
      );
    });
  });

  group('IntegrationValidator.validateAzureResourcesTemplateInput', () {
    test('accepts region input', () {
      expect(
        () => IntegrationValidator.validateAzureResourcesTemplateInput({
          'region': 'Canada Central',
        }),
        returnsNormally,
      );
    });

    test('accepts location input alias', () {
      expect(
        () => IntegrationValidator.validateAzureResourcesTemplateInput({
          'location': 'East_US2',
        }),
        returnsNormally,
      );
    });

    test('rejects invalid Azure location characters', () {
      expect(
        () => IntegrationValidator.validateAzureResourcesTemplateInput({
          'region': 'canada-central',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('Azure location'),
          ),
        ),
      );
    });
  });

  group('IntegrationValidator.normalizeAzureLocation', () {
    test('normalizes Azure display names to ARM location values', () {
      expect(
        IntegrationValidator.normalizeAzureLocation('Canada Central'),
        'canadacentral',
      );
      expect(
        IntegrationValidator.normalizeAzureLocation('East_US2'),
        'eastus2',
      );
    });
  });

  group('IntegrationValidator.validateGcpDeploymentConfig', () {
    test('requires an explicit runtime target', () {
      expect(
        () => IntegrationValidator.validateGcpDeploymentConfig(
          region: 'us-central1',
          artifactRepository: 'customer-repo',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('runtimeTarget'),
          ),
        ),
      );
    });

    test('allows Cloud Run config without a fixed service name', () {
      expect(
        () => IntegrationValidator.validateGcpDeploymentConfig(
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'cloud_run',
        ),
        returnsNormally,
      );
    });

    test('requires namespace for GKE config', () {
      expect(
        () => IntegrationValidator.validateGcpDeploymentConfig(
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'gke',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('namespace'),
          ),
        ),
      );
    });

    test('allows explicit GKE config with namespace', () {
      expect(
        () => IntegrationValidator.validateGcpDeploymentConfig(
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'gke',
          namespace: 'customer-runtime',
        ),
        returnsNormally,
      );
    });
  });

  group('IntegrationValidator.validateAwsDeploymentConfig', () {
    test('accepts complete Lambda container deployment config', () {
      expect(
        () => IntegrationValidator.validateAwsDeploymentConfig(
          codebuildProject: 'dcf-lambda-build',
          ecrRepositoryUri:
              '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
          lambdaExecutionRoleArn:
              'arn:aws:iam::123456789012:role/lambda-execution-role',
          region: 'us-east-1',
        ),
        returnsNormally,
      );
    });

    test('rejects ECR repository URI from a different region', () {
      expect(
        () => IntegrationValidator.validateAwsDeploymentConfig(
          codebuildProject: 'dcf-lambda-build',
          ecrRepositoryUri:
              '123456789012.dkr.ecr.us-west-2.amazonaws.com/dcf-lambda-repo',
          lambdaExecutionRoleArn:
              'arn:aws:iam::123456789012:role/lambda-execution-role',
          region: 'us-east-1',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('ECR repository region'),
          ),
        ),
      );
    });

    test('rejects malformed Lambda execution role ARN', () {
      expect(
        () => IntegrationValidator.validateAwsDeploymentConfig(
          codebuildProject: 'dcf-lambda-build',
          ecrRepositoryUri:
              '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
          lambdaExecutionRoleArn: 'lambda-execution-role',
          region: 'us-east-1',
        ),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('Lambda execution role ARN'),
          ),
        ),
      );
    });
  });

  group('IntegrationValidator.validateGcpWifInput', () {
    final validBody = {
      'gcpProjectId': 'my-gcp-project-123',
      'serviceAccountEmail':
          'dcf-worker@my-gcp-project-123.iam.gserviceaccount.com',
      'workloadIdentityProjectNumber': '123456789012',
      'workloadIdentityPool': 'dcf-pool',
      'workloadIdentityProvider': 'dcf-provider',
    };

    test('accepts the canonical split-field shape', () {
      expect(
        () => IntegrationValidator.validateGcpWifInput(validBody),
        returnsNormally,
      );
    });

    test('rejects workloadIdentityAudience on the public API', () {
      expect(
        () => IntegrationValidator.validateGcpWifInput({
          ...validBody,
          'workloadIdentityAudience':
              '//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/providers/dcf-provider',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains('workloadIdentityAudience is not supported'),
          ),
        ),
      );
    });

    test('rejects full provider resource names in workloadIdentityProvider', () {
      expect(
        () => IntegrationValidator.validateGcpWifInput({
          ...validBody,
          'workloadIdentityProvider':
              'projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/providers/dcf-provider',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains(
              'workloadIdentityProvider must be a workload identity provider ID',
            ),
          ),
        ),
      );
    });

    test('rejects full pool resource names in workloadIdentityPool', () {
      expect(
        () => IntegrationValidator.validateGcpWifInput({
          ...validBody,
          'workloadIdentityPool':
              'projects/123456789012/locations/global/workloadIdentityPools/dcf-pool',
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            contains(
              'workloadIdentityPool must be a workload identity pool ID',
            ),
          ),
        ),
      );
    });
  });
}
