import 'package:dartcloudfunctions_api/middleware/azure_wif_template_request.dart';
import 'package:test/test.dart';

void main() {
  group('Azure public template matcher', () {
    test('matches tokenized WIF and resources template download routes', () {
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/wif/template/token-456',
        ),
        isTrue,
      );
      expect(
        isAzurePublicTemplatePath(
          'projects/project-123/integrations/azure/wif/template/token-456',
        ),
        isTrue,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/resources/template/token-456',
        ),
        isTrue,
      );
    });

    test('rejects neighboring Azure routes', () {
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/wif/register',
        ),
        isFalse,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/wif/verify',
        ),
        isFalse,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/wif/template',
        ),
        isFalse,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/wif/template/token-456/extra',
        ),
        isFalse,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/resources/template',
        ),
        isFalse,
      );
      expect(
        isAzurePublicTemplatePath(
          'api/v1/projects/project-123/integrations/azure/resources/verify',
        ),
        isFalse,
      );
    });
  });
}
