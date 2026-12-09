import 'package:shelf/shelf.dart';

final RegExp _azurePublicTemplatePathPattern = RegExp(
  r'^(?:api/v1/)?projects/[^/]+/integrations/azure/(?:wif|resources)/template/[^/]+$',
);

bool isAzurePublicTemplatePath(String path) {
  return _azurePublicTemplatePathPattern.hasMatch(path);
}

bool isAzurePublicTemplateRequest(Request request, {bool allowOptions = false}) {
  final method = request.method.toUpperCase();
  if (method != 'GET' && !(allowOptions && method == 'OPTIONS')) {
    return false;
  }

  return isAzurePublicTemplatePath(request.url.path);
}

bool isAzureWifTemplatePath(String path) => isAzurePublicTemplatePath(path);

bool isAzureWifTemplateRequest(Request request, {bool allowOptions = false}) =>
    isAzurePublicTemplateRequest(request, allowOptions: allowOptions);
