import 'package:dartcloudfunctions_api/modules/billing/billing_product_markers.dart';
import 'package:test/test.dart';

void main() {
  test('checkout metadata identifies DartCloudFunctions Stripe events', () {
    expect(dartCloudFunctionsCheckoutMetadata, const {
      'product_key': 'dartcloudfunctions',
      'product_name': 'DartCloudFunctions',
    });
  });

  group('isDartCloudFunctionsStripeSubscription', () {
    test(
      'matches the tenant stored subscription id for legacy DCF records',
      () {
        expect(
          isDartCloudFunctionsStripeSubscription({
            'id': 'sub_dcf_123',
          }, tenantSubscriptionId: 'sub_dcf_123'),
          isTrue,
        );
      },
    );

    test('matches subscription metadata product key', () {
      expect(
        isDartCloudFunctionsStripeSubscription({
          'id': 'sub_dcf_456',
          'metadata': {'product_key': 'dartcloudfunctions'},
        }),
        isTrue,
      );
    });

    test('matches expanded price product metadata product key', () {
      expect(
        isDartCloudFunctionsStripeSubscription({
          'id': 'sub_dcf_789',
          'items': {
            'data': [
              {
                'price': {
                  'id': 'price_standard_annual',
                  'product': {
                    'id': 'prod_dcf',
                    'metadata': {'productKey': 'dartcloudfunctions'},
                  },
                },
              },
            ],
          },
        }),
        isTrue,
      );
    });

    test('matches DCF price lookup key product hint', () {
      expect(
        isDartCloudFunctionsStripeSubscription({
          'id': 'sub_dcf_lookup',
          'items': {
            'data': [
              {
                'price': {
                  'id': 'price_dcf_enhanced',
                  'lookup_key':
                      'dartcloudfunctions_enhanced_annual_january_2025',
                },
              },
            ],
          },
        }),
        isTrue,
      );
    });

    test('does not treat another Aortem product subscription as DCF-owned', () {
      expect(
        isDartCloudFunctionsStripeSubscription({
          'id': 'sub_intellitoggle_123',
          'metadata': {'product_key': 'intellitoggle'},
          'items': {
            'data': [
              {
                'price': {'id': 'price_standard_annual'},
              },
            ],
          },
        }),
        isFalse,
      );
    });

    test('does not let tenant external id override another product marker', () {
      expect(
        isDartCloudFunctionsStripeSubscription({
          'id': 'sub_intellitoggle_123',
          'metadata': {'product_key': 'intellitoggle'},
          'items': {
            'data': [
              {
                'price': {
                  'id': 'price_standard_annual',
                  'product': {
                    'metadata': {'productKey': 'intellitoggle'},
                  },
                },
              },
            ],
          },
        }, tenantSubscriptionId: 'sub_intellitoggle_123'),
        isFalse,
      );
    });

    test(
      'keeps legacy tenant external id fallback when product markers are absent',
      () {
        expect(
          isDartCloudFunctionsStripeSubscription({
            'id': 'sub_legacy_dcf_123',
            'items': {
              'data': [
                {
                  'price': {'id': 'price_standard_annual'},
                },
              ],
            },
          }, tenantSubscriptionId: 'sub_legacy_dcf_123'),
          isTrue,
        );
      },
    );

    test(
      'does not let tenant external id override another product price hint',
      () {
        expect(
          isDartCloudFunctionsStripeSubscription({
            'id': 'sub_intellitoggle_456',
            'items': {
              'data': [
                {
                  'price': {
                    'id': 'price_intellitoggle_enhanced',
                    'lookup_key': 'intellitoggle_enhanced_annual_january_2025',
                    'nickname': 'intellitoggle_enhanced_annual_january_2025',
                  },
                },
              ],
            },
          }, tenantSubscriptionId: 'sub_intellitoggle_456'),
          isFalse,
        );
      },
    );
  });
}
