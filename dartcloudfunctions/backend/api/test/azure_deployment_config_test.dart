import 'package:dartcloudfunctions_api/modules/deploy/azure_deployment_config.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeAzureIntegrationConfig', () {
    test('flattens verified resources into deploy-time aliases', () {
      final normalized = normalizeAzureIntegrationConfig({
        'tenant_id': 'tenant-123',
        'client_id': 'client-123',
        'subscription_id': 'sub-123',
        'resource_group': 'dartcloudfunctions',
        'verified_resources': {
          'acr': {
            'exists': true,
            'names': ['AcrDcfTest'],
          },
          'appService': {
            'exists': true,
            'names': ['AsDcfTest'],
          },
        },
      });

      expect(normalized['acr_name'], 'AcrDcfTest');
      expect(normalized['acrName'], 'AcrDcfTest');
      expect(normalized['app_name'], 'AsDcfTest');
      expect(normalized['appName'], 'AsDcfTest');
      expect(normalized['repository'], 'asdcftest');
      expect(normalized['imageRepository'], 'asdcftest');
      expect(normalized['container_app_name'], 'AsDcfTest');
      expect(normalized['containerAppName'], 'AsDcfTest');
      expect(normalized['subscriptionId'], 'sub-123');
      expect(normalized['resourceGroup'], 'dartcloudfunctions');
      expect(normalized['tenantId'], 'tenant-123');
      expect(normalized['clientId'], 'client-123');
    });

    test('normalizes federated token file aliases', () {
      final normalized = normalizeAzureIntegrationConfig({
        'federated_token_file': '/var/run/secrets/custom/azure-token',
      });

      expect(
        normalized['azureFederatedTokenFile'],
        '/var/run/secrets/custom/azure-token',
      );
      expect(
        normalized['azure_federated_token_file'],
        '/var/run/secrets/custom/azure-token',
      );
    });
  });

  group('resolveAzureDeploymentTarget', () {
    test('hydrates missing target values from integration config', () {
      final target = resolveAzureDeploymentTarget(
        target: const <String, dynamic>{},
        metadata: const <String, dynamic>{},
        integrationConfig: {
          'subscription_id': 'sub-123',
          'resource_group': 'dartcloudfunctions',
          'verified_resources': {
            'acr': {
              'exists': true,
              'names': ['AcrDcfTest'],
            },
            'appService': {
              'exists': true,
              'names': ['AsDcfTest'],
            },
          },
        },
      );

      expect(target['subscriptionId'], 'sub-123');
      expect(target['resourceGroup'], 'dartcloudfunctions');
      expect(target['acrName'], 'AcrDcfTest');
      expect(target['appName'], 'AsDcfTest');
      expect(target['repository'], 'asdcftest');
      expect(target['imageRepository'], 'asdcftest');
      expect(target['containerAppName'], 'AsDcfTest');
    });
  });

  group('resolveAzureDeploymentAuth', () {
    test('hydrates missing auth values from integration config', () {
      final auth = resolveAzureDeploymentAuth(
        auth: const <String, dynamic>{},
        metadata: const <String, dynamic>{},
        integrationConfig: {
          'tenant_id': 'tenant-123',
          'client_id': 'client-123',
        },
      );

      expect(auth['tenantId'], 'tenant-123');
      expect(auth['clientId'], 'client-123');
    });

    test('hydrates federated token file from integration config aliases', () {
      final auth = resolveAzureDeploymentAuth(
        auth: const <String, dynamic>{},
        metadata: const <String, dynamic>{},
        integrationConfig: {
          'federated_token_file': '/var/run/secrets/custom/azure-token',
        },
      );

      expect(
        auth['azureFederatedTokenFile'],
        '/var/run/secrets/custom/azure-token',
      );
    });
  });

  group('resolveAzureFederatedTokenFile', () {
    test('prefers explicit undeploy metadata env override', () {
      final tokenFile = resolveAzureFederatedTokenFile(
        auth: const <String, dynamic>{},
        metadata: const {
          'AZURE_FEDERATED_TOKEN_FILE': '/var/run/secrets/override/azure-token',
        },
        integrationConfig: const {
          'federated_token_file': '/var/run/secrets/custom/azure-token',
        },
      );

      expect(tokenFile, '/var/run/secrets/override/azure-token');
    });
  });

  group('sanitizeAzureAcrRepositoryName', () {
    test(
      'normalizes Azure app names into valid lowercase ACR repositories',
      () {
        expect(sanitizeAzureAcrRepositoryName('AsDcfTest'), 'asdcftest');
        expect(sanitizeAzureAcrRepositoryName('My Test_App'), 'my-test_app');
      },
    );
  });
}
