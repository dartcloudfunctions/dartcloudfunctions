import 'package:dartcloudfunctions_api/modules/integration/azure_wif_portal_url.dart';
import 'package:test/test.dart';

void main() {
  group('buildAzurePortalTemplateDeploymentUrl', () {
    test('builds a portal URL from a public tokenized template URL', () {
      final url = buildAzurePortalTemplateDeploymentUrl(
        tenantId: '986b2c32-bd00-4321-bb94-114576f34831',
        templateUrl:
            'https://api.example.com/api/v1/projects/proj_123/integrations/azure/wif/template/token_456',
      );

      expect(
        url,
        'https://portal.azure.com/#@986b2c32-bd00-4321-bb94-114576f34831/create/Microsoft.Template/uri/https%3A%2F%2Fapi.example.com%2Fapi%2Fv1%2Fprojects%2Fproj_123%2Fintegrations%2Fazure%2Fwif%2Ftemplate%2Ftoken_456',
      );
    });

    test('rejects non-absolute template URLs', () {
      expect(
        () => buildAzurePortalTemplateDeploymentUrl(
          tenantId: 'tenant',
          templateUrl: '/bootstrap_arm.json',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
