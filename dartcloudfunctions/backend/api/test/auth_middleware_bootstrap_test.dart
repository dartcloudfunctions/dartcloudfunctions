import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:test/test.dart';

void main() {
  group('user bootstrap error helpers', () {
    test('builds generic payload for non-schema bootstrap errors', () {
      final payload = buildUserBootstrapErrorPayload(
        StateError('tenant bootstrap failed'),
      );

      expect(payload['error'], 'User bootstrap failed');
      expect(payload['code'], 'USER_BOOTSTRAP_FAILED');
      expect(payload['details'], contains('tenant bootstrap failed'));
      expect(payload.containsKey('migration'), isFalse);
    });
  });
}
