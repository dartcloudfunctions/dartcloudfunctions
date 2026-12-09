import 'package:dartcloudfunctions_api/modules/integration/gcp_wif_remediation.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';
import 'package:test/test.dart';

void main() {
  group('GCP WIF remediation guidance', () {
    test('uses Workload Identity User guidance for service account binding', () {
      final instruction = buildGcpWifSetupInstruction(
        serviceAccountEmail:
            'dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com',
        workloadIdentity: const GcpWorkloadIdentitySettings(
          audience:
              '//iam.googleapis.com/projects/1085359854476/locations/global/workloadIdentityPools/dcf-gke-pool/providers/dcf-gke-provider',
          projectNumber: '1085359854476',
          pool: 'dcf-gke-pool',
          provider: 'dcf-gke-provider',
          providerResource:
              'projects/1085359854476/locations/global/workloadIdentityPools/dcf-gke-pool/providers/dcf-gke-provider',
        ),
        subject:
            'system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev',
      );

      expect(instruction.role, 'roles/iam.workloadIdentityUser');
      expect(instruction.command, contains('roles/iam.workloadIdentityUser'));
      expect(
        instruction.command,
        contains(
          'principal://iam.googleapis.com/projects/1085359854476/locations/global/workloadIdentityPools/dcf-gke-pool/subject/system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev',
        ),
      );
      expect(
        instruction.command.toLowerCase(),
        isNot(contains('serviceaccounttokencreator')),
      );
    });
  });
}
