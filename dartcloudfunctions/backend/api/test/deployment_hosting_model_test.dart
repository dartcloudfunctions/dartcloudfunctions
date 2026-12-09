import 'package:dartcloudfunctions_api/modules/deploy/deployment_hosting_model.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeDeploymentHostingModel', () {
    test('defaults Azure deployments to App Service container metadata', () {
      expect(
        normalizeDeploymentHostingModel(provider: 'azure'),
        'app_service_container',
      );
    });

    test(
      'maps legacy Azure aca_functionapp alias to App Service container',
      () {
        expect(
          normalizeDeploymentHostingModel(
            provider: 'azure',
            requestedHostingModel: 'aca_functionapp',
          ),
          'app_service_container',
        );
      },
    );

    test('defaults AWS deployments to lambda', () {
      expect(normalizeDeploymentHostingModel(provider: 'aws'), 'lambda');
    });

    test(
      'does not default GCP deployments without an explicit runtime target',
      () {
        expect(normalizeDeploymentHostingModel(provider: 'gcp'), '');
      },
    );

    test('preserves explicit non-legacy hosting models', () {
      expect(
        normalizeDeploymentHostingModel(
          provider: 'gcp',
          requestedHostingModel: 'cloud_run',
        ),
        'cloud_run',
      );
    });
  });
}
