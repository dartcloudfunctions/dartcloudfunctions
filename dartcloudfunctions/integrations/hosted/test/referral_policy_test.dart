import 'package:test/test.dart';
import 'package:dcf_hosted_integrations/referral_policy.dart';

void main() {
  const id = 'f6e56464-9e88-4aaf-a737-07096b0eb65c';
  test('external checkout accepts only provider-shaped IDs', () {
    expect(eligibleReferralId(id, 'customer@example.com'), id);
    expect(eligibleReferralId('brian25', 'customer@example.com'), isNull);
    expect(eligibleReferralId(null, 'customer@example.com'), isNull);
    expect(eligibleReferralId(id, null), isNull);
    expect(eligibleReferralId(id, 'invalid'), isNull);
  });
  test('all internal domains, case variants and subdomains are excluded', () {
    for (final domain in [
      'aortem.io',
      'aortemhq.com',
      'dartapps.org',
      'pairqueue.com',
      'venturseed.com',
    ]) {
      expect(eligibleReferralId(id, 'QA+test@${domain.toUpperCase()}'), isNull);
      expect(eligibleReferralId(id, 'qa@test.$domain'), isNull);
    }
    expect(eligibleReferralId(id, 'customer@notaortem.io'), id);
  });
}
