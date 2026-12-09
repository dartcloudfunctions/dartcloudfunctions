import 'package:dartcloudfunctions_api/modules/deploy/deploy_api.dart';
import 'package:test/test.dart';

void main() {
  group('deployment preview guard', () {
    test('returns a stable disabled-submissions payload', () {
      final payload = deploymentSubmissionsDisabledPayload();

      expect(payload['code'], deploymentSubmissionsDisabledCode);
      expect(payload['error'], contains('stable dev or production backend'));
    });
  });

  group('buildProviderDeploymentFailureDetails', () {
    test('adds actionable Azure WIF mismatch details', () {
      final stderr =
          "AADSTS700213: No matching federated identity record found for presented assertion subject 'system:serviceaccount:preview-dartcloudfunctions-smoke-dcf-20260423:flux-system-dartcloudfunctions-dev'";

      final details = buildProviderDeploymentFailureDetails(
        provider: 'azure',
        stdout: 'Authenticating to Azure via Workload Identity...',
        stderr: stderr,
      );

      expect(details['errorCode'], azureFederatedIdentityMismatchCode);
      expect(
        details['federatedIdentitySubject'],
        'system:serviceaccount:preview-dartcloudfunctions-smoke-dcf-20260423:flux-system-dartcloudfunctions-dev',
      );
      expect(
        details['expectedAction'],
        contains('stable DCF dev or production backend'),
      );
    });

    test('keeps generic provider failures generic', () {
      final details = buildProviderDeploymentFailureDetails(
        provider: 'gcp',
        stdout: '',
        stderr: 'rollout failed',
      );

      expect(details.containsKey('errorCode'), isFalse);
      expect(details['stderrTail'], 'rollout failed');
    });

    test('adds terminal timeout details for stalled provider monitoring', () {
      final details = buildDeploymentMonitoringTimeoutDetails(
        provider: 'gcp',
        timeout: const Duration(minutes: 8),
        stdout: 'Submitting GCP deployment...',
        stderr: 'still waiting for rollout',
      );

      expect(details['errorCode'], deploymentMonitoringTimeoutCode);
      expect(details['timeoutSeconds'], 480);
      expect(details['stdoutTail'], 'Submitting GCP deployment...');
      expect(details['stderrTail'], 'still waiting for rollout');
      expect(
        details['summary'],
        contains('before the backend monitoring timeout'),
      );
    });
  });
}
