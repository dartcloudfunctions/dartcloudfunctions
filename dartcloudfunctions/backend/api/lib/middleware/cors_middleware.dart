import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/middleware/azure_wif_template_request.dart';
import 'package:shelf/shelf.dart';

/// Global CORS middleware.
Middleware corsMiddleware(AppConfiguration config) {
  const azurePortalOrigin = 'https://portal.azure.com';
  final allowedOrigins = config.corsAllowedOrigins;

  bool isOriginAllowed(String origin) {
    for (final allowed in allowedOrigins) {
      if (allowed.contains('*')) {
        final escaped = RegExp.escape(allowed).replaceAll(r'\*', '.*');
        final pattern = RegExp('^$escaped\$', caseSensitive: false);

        if (pattern.hasMatch(origin)) {
          return true;
        }
      } else if (origin == allowed) {
        return true;
      }
    }

    return false;
  }

  return (Handler innerHandler) {
    return (Request request) async {
      final origin = request.headers['origin'];
      final isAzurePortalTemplateRequest =
          origin == azurePortalOrigin &&
          isAzurePublicTemplateRequest(request, allowOptions: true);

      if (request.method == 'OPTIONS') {
        if (origin != null &&
            (isOriginAllowed(origin) || isAzurePortalTemplateRequest)) {
          return Response.ok('', headers: _buildCorsHeaders(origin));
        }

        return Response.ok('');
      }

      final response = await innerHandler(request);

      if (origin != null &&
          (isOriginAllowed(origin) || isAzurePortalTemplateRequest)) {
        return response.change(
          headers: {...response.headers, ..._buildCorsHeaders(origin)},
        );
      }

      return response;
    };
  };
}

Map<String, String> _buildCorsHeaders(String origin) {
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
    'Access-Control-Allow-Headers':
        'Origin, X-Requested-With, Content-Type, Accept, Authorization, X-Tenant-ID, X-Aortem-Organization, x-client-device-id, x-device-name, x-device-type',
    'Access-Control-Allow-Credentials': 'true',
  };
}
