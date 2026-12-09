import 'dart:convert';

import 'package:dartcloudfunctions_api/route/public_metadata_routes.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('public metadata routes', () {
    final handler = PublicMetadataRoutes().router;

    test('root identifies the service without allowing indexing', () async {
      final response = await handler(
        Request('GET', Uri.parse('https://example.com/')),
      );
      final body = jsonDecode(await response.readAsString());

      expect(response.statusCode, 200);
      expect(response.headers['x-robots-tag'], 'noindex, nofollow');
      expect(body['service'], 'DartCloudFunctions API');
      expect(body['documentation'], 'https://docs.dartcloudfunctions.com');
    });

    test('robots policy blocks crawling of the service', () async {
      final response = await handler(
        Request('GET', Uri.parse('https://example.com/robots.txt')),
      );

      expect(response.statusCode, 200);
      expect(response.headers['content-type'], 'text/plain; charset=utf-8');
      expect(
        await response.readAsString(),
        'User-agent: *\n'
        'Disallow: /api/\n'
        'Disallow: /auth\n'
        'Disallow: /health\n'
        'Disallow: /v1/\n'
        'Disallow: /webhooks/\n',
      );
    });
  });

  group('isPublicMetadataPath', () {
    test('allows only root and robots.txt through outer authentication', () {
      expect(isPublicMetadataPath(''), isTrue);
      expect(isPublicMetadataPath('robots.txt'), isTrue);
      expect(isPublicMetadataPath('api/v1/projects'), isFalse);
      expect(isPublicMetadataPath('robots.txt/private'), isFalse);
    });
  });
}
