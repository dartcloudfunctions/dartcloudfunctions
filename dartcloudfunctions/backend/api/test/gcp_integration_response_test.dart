import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:test/test.dart';

void main() {
  group('GCP integration response serialization', () {
    test(
      'prefers config.service_account_email over stale account_identifier',
      () {
        final integration = Integration(
          id: 11,
          projectId: 'project-123',
          provider: 'gcp',
          accountIdentifier:
              'flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com',
          config: {
            'auth_type': 'workload_identity_federation',
            'project_id': 'venturseed-website-dev',
            'service_account_email':
                'dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com',
            'workload_identity_project_number': '1085359854476',
            'workload_identity_pool': 'dcf-gke-pool',
            'workload_identity_provider': 'dcf-gke-provider',
          },
          status: 'connected',
          createdAt: DateTime.utc(2026, 4, 22, 22, 9, 0),
          updatedAt: DateTime.utc(2026, 4, 22, 22, 9, 6),
        );

        final json = integration.toJson();

        expect(
          json['account_identifier'],
          'dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com',
        );
      },
    );

    test('keeps account_identifier for non-GCP providers', () {
      final integration = Integration(
        id: 7,
        projectId: 'project-123',
        provider: 'azure',
        accountIdentifier: 'sub-123',
        config: {'subscription_id': 'sub-123', 'client_secret': 'hidden'},
        status: 'connected',
        createdAt: DateTime.utc(2026, 4, 22, 22, 9, 0),
        updatedAt: DateTime.utc(2026, 4, 22, 22, 9, 6),
      );

      final json = integration.toJson();

      expect(json['account_identifier'], 'sub-123');
      expect(json['config'], isNot(contains('client_secret')));
    });
  });
}
