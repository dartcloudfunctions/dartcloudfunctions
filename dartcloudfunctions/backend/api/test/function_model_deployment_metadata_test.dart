import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:test/test.dart';

void main() {
  group('FunctionModel deployment metadata', () {
    test('serializes latest deployment fields for list responses', () {
      final now = DateTime.parse('2026-04-12T02:00:00Z');
      final model = FunctionModel(
        id: 'fn_123',
        projectId: 'project_123',
        tenantId: 'tenant_123',
        name: 'process-payment',
        description: 'Processes payments',
        lastChangeBy: 'tester',
        accessManagement: 'public',
        codeFile: 'main.dart',
        pubspecYamlFile: 'name: process_payment',
        dockerFile: 'FROM dart:stable',
        status: 'healthy',
        endpoint: 'https://example.com/fn',
        triggerType: 'public',
        runtime: '3.11.0',
        latestDeploymentId: 'dep_123',
        latestDeploymentStatus: 'succeeded',
        latestDeploymentProvider: 'gcp',
        latestDeploymentHostingModel: 'cloud_run',
        latestDeploymentEndpoint: 'https://example.com/fn',
        latestDeploymentCreatedAt: now,
        latestDeploymentUpdatedAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final json = model.toJson();

      expect(json['latest_deployment_id'], 'dep_123');
      expect(json['latest_deployment_status'], 'succeeded');
      expect(json['latest_deployment_provider'], 'gcp');
      expect(json['latest_deployment_hosting_model'], 'cloud_run');
      expect(json['latest_deployment_endpoint'], 'https://example.com/fn');
      expect(json['latest_deployment'], {
        'id': 'dep_123',
        'status': 'succeeded',
        'provider': 'gcp',
        'hosting_model': 'cloud_run',
        'endpoint': 'https://example.com/fn',
        'created_at': '2026-04-12T02:00:00.000Z',
        'updated_at': '2026-04-12T02:00:00.000Z',
      });
    });

    test('parses latest deployment fields from repository rows', () {
      final model = FunctionModel.fromJson({
        'id': 'fn_123',
        'project_id': 'project_123',
        'tenant_id': 'tenant_123',
        'name': 'process-payment',
        'description': 'Processes payments',
        'last_change_by': 'tester',
        'access_management': 'public',
        'code_file': 'main.dart',
        'pubspec_yaml': 'name: process_payment',
        'docker_file': 'FROM dart:stable',
        'status': 'healthy',
        'endpoint': 'https://example.com/fn',
        'trigger_type': 'public',
        'runtime': '3.11.0',
        'latest_deployment_id': 'dep_123',
        'latest_deployment_status': 'succeeded',
        'latest_deployment_provider': 'gcp',
        'latest_deployment_hosting_model': 'cloud_run',
        'latest_deployment_endpoint': 'https://example.com/fn',
        'latest_deployment_created_at': '2026-04-12T02:00:00Z',
        'latest_deployment_updated_at': '2026-04-12T02:05:00Z',
        'created_at': '2026-04-12T01:00:00Z',
        'updated_at': '2026-04-12T01:05:00Z',
      });

      expect(model.latestDeploymentId, 'dep_123');
      expect(model.latestDeploymentStatus, 'succeeded');
      expect(model.latestDeploymentProvider, 'gcp');
      expect(model.latestDeploymentHostingModel, 'cloud_run');
      expect(model.latestDeploymentEndpoint, 'https://example.com/fn');
      expect(
        model.latestDeploymentCreatedAt,
        DateTime.parse('2026-04-12T02:00:00Z'),
      );
      expect(
        model.latestDeploymentUpdatedAt,
        DateTime.parse('2026-04-12T02:05:00Z'),
      );
    });

    test('normalizes legacy Azure hosting-model aliases in responses', () {
      final model = FunctionModel.fromJson({
        'id': 'fn_azure',
        'project_id': 'project_123',
        'tenant_id': 'tenant_123',
        'name': 'azure-fn',
        'description': '',
        'last_change_by': 'tester',
        'access_management': 'public',
        'code_file': 'main.dart',
        'pubspec_yaml': 'name: azure_fn',
        'docker_file': 'FROM dart:stable',
        'status': 'healthy',
        'latest_deployment_provider': 'azure',
        'latest_deployment_hosting_model': 'aca_functionapp',
        'created_at': '2026-04-12T01:00:00Z',
        'updated_at': '2026-04-12T01:05:00Z',
      });

      expect(model.latestDeploymentHostingModel, 'app_service_container');
      expect(
        model.toJson()['latest_deployment_hosting_model'],
        'app_service_container',
      );
      expect(
        (model.toJson()['latest_deployment']
            as Map<String, dynamic>)['hosting_model'],
        'app_service_container',
      );
    });
  });
}
