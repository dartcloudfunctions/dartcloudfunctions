import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';
import 'package:test/test.dart';

void main() {
  group('buildGcpStsAudience', () {
    test(
      'builds audience from request-style project number and provider ids',
      () {
        final audience = buildGcpStsAudience(
          source: {
            'workloadIdentityProjectNumber': '801290494361',
            'workloadIdentityPool': 'dcf-gke-pool',
            'workloadIdentityProvider': 'dcf-gke-provider',
          },
        );

        expect(
          audience,
          '//iam.googleapis.com/projects/801290494361/locations/global/workloadIdentityPools/dcf-gke-pool/providers/dcf-gke-provider',
        );
      },
    );

    test('accepts a normalized stored audience via workload_identity_audience', () {
      final audience = buildGcpStsAudience(
        source: {
          'workload_identity_audience':
              '//iam.googleapis.com/projects/801290494361/locations/global/workloadIdentityPools/gitlab-nonprod/providers/gitlab-com',
        },
      );

      expect(
        audience,
        '//iam.googleapis.com/projects/801290494361/locations/global/workloadIdentityPools/gitlab-nonprod/providers/gitlab-com',
      );
    });

    test('accepts a normalized stored provider resource', () {
      final audience = buildGcpStsAudience(
        source: {
          'workload_identity_provider_resource':
              'projects/801290494361/locations/global/workloadIdentityPools/legacy-pool/providers/legacy-provider',
        },
      );

      expect(
        audience,
        '//iam.googleapis.com/projects/801290494361/locations/global/workloadIdentityPools/legacy-pool/providers/legacy-provider',
      );
    });

    test('fails fast when configuration is missing', () {
      expect(
        () => buildGcpStsAudience(source: const {}),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Missing GCP Workload Identity configuration'),
          ),
        ),
      );
    });

    test('fails fast when project number is not numeric', () {
      expect(
        () => buildGcpStsAudience(
          source: {
            'workloadIdentityProjectNumber': 'dartcloudfunctions-dev',
            'workloadIdentityPool': 'dcf-gke-pool',
            'workloadIdentityProvider': 'dcf-gke-provider',
          },
        ),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains(
              'workloadIdentityProjectNumber must be the numeric project number',
            ),
          ),
        ),
      );
    });
  });
}
