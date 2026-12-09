import 'dart:convert';

import 'package:ds_shelf/ds_shelf.dart';

const _robotsPath = 'robots.txt';

bool isPublicMetadataPath(String path) => path.isEmpty || path == _robotsPath;

class PublicMetadataRoutes {
  Router get router {
    final router = Router();

    router.get('/', _serviceMetadata);
    router.get('/robots.txt', _robotsPolicy);

    return router;
  }

  Response _serviceMetadata(Request _) => Response.ok(
    jsonEncode({
      'service': 'DartCloudFunctions API',
      'documentation': 'https://docs.dartcloudfunctions.com',
    }),
    headers: const {
      'content-type': 'application/json; charset=utf-8',
      'x-robots-tag': 'noindex, nofollow',
      'cache-control': 'public, max-age=3600',
    },
  );

  Response _robotsPolicy(Request _) => Response.ok(
    'User-agent: *\n'
    'Disallow: /api/\n'
    'Disallow: /auth\n'
    'Disallow: /health\n'
    'Disallow: /v1/\n'
    'Disallow: /webhooks/\n',
    headers: const {
      'content-type': 'text/plain; charset=utf-8',
      'cache-control': 'public, max-age=86400',
    },
  );
}
