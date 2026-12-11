import 'package:dartcloudfunctions_api/route/route.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';

void main() {
  final paths = [
    '/api/v1/billing/checkout',
    '/webhooks/stripe',
    '/v1/webhooks/stripe',
  ];

  test(
    'public requests cannot start a checkout or acknowledge a webhook',
    () async {
      final router = Router();
      mountBillingRoutes(router, null);
      for (final path in paths) {
        final response = await router.call(
          Request('POST', Uri.parse('https://example.test$path')),
        );
        expect(response.statusCode, 503);
        expect(
          await response.readAsString(),
          contains('BILLING_INTEGRATION_UNAVAILABLE'),
        );
      }
    },
  );

  test('installed adapters receive checkout and both webhook paths', () async {
    final router = Router();
    mountBillingRoutes(router, (
      api: (_) => Response.ok('checkout'),
      webhooks: (_) => Response.ok('webhook'),
    ));
    for (final path in paths) {
      final response = await router.call(
        Request('POST', Uri.parse('https://example.test$path')),
      );
      expect(
        await response.readAsString(),
        path.endsWith('checkout') ? 'checkout' : 'webhook',
      );
    }
  });
}
