import 'package:dartcloudfunctions_api/modules/billing/billing_product_markers.dart';
import 'package:test/test.dart';

void main() {
  test(
    'ignores the audited foreign subscription and renewal invoice shapes',
    () {
      final metadata = {'product_key': 'intellitoggle'};
      for (final object in <Map<String, dynamic>>[
        {'metadata': metadata},
        {
          'metadata': {},
          'subscription_details': {'metadata': metadata},
        },
        {
          'parent': {
            'subscription_details': {'metadata': metadata},
          },
        },
        {
          'lines': {
            'data': [
              {'metadata': metadata},
            ],
          },
        },
        {
          'lines': {
            'data': [
              {
                'price': {'lookup_key': 'intellitoggle_standard_annual'},
              },
            ],
          },
        },
      ]) {
        expect(isDartCloudFunctionsBillingEvent(object), isFalse);
      }
    },
  );
  test('keeps own-product and unmarked legacy events eligible', () {
    expect(
      isDartCloudFunctionsBillingEvent({
        'metadata': {'product_key': 'dartcloudfunctions'},
      }),
      isTrue,
    );
    expect(isDartCloudFunctionsBillingEvent({'metadata': {}}), isTrue);
  });
}
