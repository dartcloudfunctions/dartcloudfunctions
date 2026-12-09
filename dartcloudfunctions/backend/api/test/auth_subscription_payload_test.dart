import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:test/test.dart';

void main() {
  group('normalizeAuthSubscriptionPayload', () {
    test('defaults to none/inactive instead of sandbox when missing', () {
      final result = normalizeAuthSubscriptionPayload(null);

      expect(result['plan'], 'none');
      expect(result['status'], 'inactive');
      expect(result['billingCycle'], 'annual');
      expect(result['trialEndDate'], isNull);
      expect(result['externalId'], isNull);
    });

    test('preserves a paid subscription plan', () {
      final result = normalizeAuthSubscriptionPayload({
        'plan': 'standard',
        'status': 'active',
        'billingCycle': 'monthly',
        'externalId': 'sub_123',
      });

      expect(result['plan'], 'standard');
      expect(result['status'], 'active');
      expect(result['billingCycle'], 'monthly');
      expect(result['externalId'], 'sub_123');
    });

    test('fills blank fields without overwriting real values', () {
      final result = normalizeAuthSubscriptionPayload({
        'plan': 'enhanced',
        'status': '',
      });

      expect(result['plan'], 'enhanced');
      expect(result['status'], 'inactive');
      expect(result['billingCycle'], 'annual');
    });
  });
}
