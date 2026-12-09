import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:test/test.dart';

void main() {
  group('auth email resolution helpers', () {
    test('extracts a real email from token identities', () {
      final email = extractVerifiedEmailCandidate({
        'email': 'uid@google.noemail.com',
        'firebase': {
          'identities': {
            'email': ['owner@example.com'],
          },
        },
      });

      expect(email, 'owner@example.com');
    });

    test('extracts a real email from Firebase lookup provider rawId', () {
      final email = extractLookupEmailCandidate({
        'email': 'uid@google.noemail.com',
        'providerUserInfo': [
          {'providerId': 'google.com', 'rawId': 'owner@example.com'},
        ],
      });

      expect(email, 'owner@example.com');
    });

    test('extracts a real email from Firebase lookup federatedId', () {
      final email = extractLookupEmailCandidate({
        'providerUserInfo': [
          {'providerId': 'google.com', 'federatedId': 'owner@example.com'},
        ],
      });

      expect(email, 'owner@example.com');
    });

    test('extracts a Google identity id from provider lookup data', () {
      final googleId = extractGoogleIdentityId(
        {
          'firebase': {
            'identities': {
              'google.com': ['should-not-be-used-when-provider-info-exists'],
            },
          },
        },
        {
          'providerUserInfo': [
            {'providerId': 'google.com', 'rawId': 'google-user-1234567890'},
          ],
        },
      );

      expect(googleId, 'google-user-1234567890');
    });

    test('extracts a Google identity id from token identities', () {
      final googleId = extractGoogleIdentityId({
        'firebase': {
          'identities': {
            'google.com': ['google-user-1234567890'],
          },
        },
      });

      expect(googleId, 'google-user-1234567890');
    });

    test('detects synthetic auth emails', () {
      expect(isSyntheticAuthEmail('abc123@google.noemail.com'), isTrue);
      expect(isSyntheticAuthEmail('abc123@google.com'), isTrue);
      expect(isSyntheticAuthEmail('owner@example.com'), isFalse);
    });

    test(
      'can explicitly allow token email fallback for provider bootstrap',
      () {
        final token = {
          'email': 'abc123@google.com',
          'firebase': {
            'sign_in_provider': 'google.com',
            'identities': {
              'google.com': ['abc123'],
            },
          },
        };

        expect(extractVerifiedEmailCandidate(token), isNull);
        expect(
          extractVerifiedEmailCandidate(token, allowSyntheticEmail: true),
          'abc123@google.com',
        );
      },
    );
  });
}
