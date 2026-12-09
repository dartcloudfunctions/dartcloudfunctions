import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_jwt.dart';
import 'package:test/test.dart';

void main() {
  group('OAuth2JwtCodec', () {
    const issuer = 'https://api.example.test';

    test('issues and verifies scoped client credentials claims', () {
      final codec = OAuth2JwtCodec(secret: 'test-secret', issuer: issuer);
      final now = DateTime.utc(2026, 1, 1, 12);

      final token = codec.issue(
        clientId: 'dcfc_client',
        tenantId: 'tenant-1',
        projectId: 'project-1',
        environment: 'development',
        scopes: const ['projects:read', 'functions:write'],
        lifetime: const Duration(minutes: 10),
        now: now,
      );

      final claims = codec.verify(
        token,
        now: now.add(const Duration(minutes: 1)),
      );

      expect(claims.clientId, 'dcfc_client');
      expect(claims.tenantId, 'tenant-1');
      expect(claims.projectId, 'project-1');
      expect(claims.environment, 'development');
      expect(claims.scopes, ['projects:read', 'functions:write']);
      expect(claims.payload['iss'], issuer);
      expect(claims.hasScope('functions:write'), isTrue);
      expect(claims.expiresAt, now.add(const Duration(minutes: 10)));
    });

    test('rejects a token signed with another secret', () {
      final token = OAuth2JwtCodec(secret: 'one', issuer: issuer).issue(
        clientId: 'client',
        tenantId: 'tenant',
        environment: 'development',
        scopes: const ['projects:read'],
        now: DateTime.utc(2026),
      );

      expect(
        () => OAuth2JwtCodec(
          secret: 'two',
          issuer: issuer,
        ).verify(token, now: DateTime.utc(2026)),
        throwsA(isA<OAuth2JwtException>()),
      );
    });

    test('rejects expired tokens', () {
      final codec = OAuth2JwtCodec(secret: 'test-secret', issuer: issuer);
      final now = DateTime.utc(2026, 1, 1, 12);
      final token = codec.issue(
        clientId: 'client',
        tenantId: 'tenant',
        environment: 'development',
        scopes: const ['projects:read'],
        lifetime: const Duration(seconds: 1),
        now: now,
      );

      expect(
        () => codec.verify(token, now: now.add(const Duration(seconds: 2))),
        throwsA(isA<OAuth2JwtException>()),
      );
    });
  });
}
