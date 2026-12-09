import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_jwt.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_service.dart';
import 'package:test/test.dart';

void main() {
  group('OAuth2Service', () {
    late _MemoryOAuth2ClientStore store;
    late OAuth2Service service;

    setUp(() {
      store = _MemoryOAuth2ClientStore();
      service = OAuth2Service(
        store: store,
        jwtCodec: OAuth2JwtCodec(
          secret: 'test-secret',
          issuer: 'https://api.example.test',
        ),
        environment: 'development',
      );
    });

    test('creates clients with a one-time secret and stored hash', () async {
      final client = await service.createClient(
        tenantId: 'tenant-1',
        name: 'CI client',
        projectId: 'project-1',
        environment: 'development',
        scopes: const ['functions:write', 'projects:read'],
      );

      expect(client.clientSecret, startsWith('dcfs_'));
      expect(client.secretHash, isNot(client.clientSecret));
      expect(
        client.lastFour,
        client.clientSecret!.substring(client.clientSecret!.length - 4),
      );
      expect(store.clients[client.id]!.clientSecret, isNull);
      expect(store.clients[client.id]!.secretHash, client.secretHash);
      expect(client.scopes, ['functions:write', 'projects:read']);
    });

    test('exchanges valid client credentials for a bearer token', () async {
      final client = await service.createClient(
        tenantId: 'tenant-1',
        name: 'Deploy client',
        environment: 'development',
        scopes: const ['deployments:write'],
      );

      final token = await service.exchangeToken(
        grantType: 'client_credentials',
        clientId: client.id,
        clientSecret: client.clientSecret!,
      );

      expect(token['token_type'], 'Bearer');
      expect(token['scope'], 'deployments:write');
      expect(store.markedUsed, contains(client.id));

      final claims = await service.verifyRequestToken(
        token['access_token'].toString(),
      );
      expect(claims.clientId, client.id);
      expect(claims.tenantId, 'tenant-1');
      expect(claims.hasScope('deployments:write'), isTrue);
    });

    test('rejects invalid, disabled, and revoked clients', () async {
      final active = await service.createClient(
        tenantId: 'tenant-1',
        name: 'Active client',
        environment: 'development',
        scopes: const ['projects:read'],
      );

      await expectLater(
        service.exchangeToken(
          grantType: 'client_credentials',
          clientId: active.id,
          clientSecret: 'wrong',
        ),
        throwsA(isA<OAuth2TokenException>()),
      );

      await service.toggleClient(
        tenantId: 'tenant-1',
        clientId: active.id,
        enabled: false,
      );
      await expectLater(
        service.exchangeToken(
          grantType: 'client_credentials',
          clientId: active.id,
          clientSecret: active.clientSecret!,
        ),
        throwsA(isA<OAuth2TokenException>()),
      );

      final revoked = await service.createClient(
        tenantId: 'tenant-1',
        name: 'Revoked client',
        environment: 'development',
        scopes: const ['projects:read'],
      );
      await service.revokeClient(tenantId: 'tenant-1', clientId: revoked.id);
      await expectLater(
        service.exchangeToken(
          grantType: 'client_credentials',
          clientId: revoked.id,
          clientSecret: revoked.clientSecret!,
        ),
        throwsA(isA<OAuth2TokenException>()),
      );
    });

    test('rejects clients created with a past expiry date', () async {
      expect(
        () => service.createClient(
          tenantId: 'tenant-1',
          name: 'Expired client',
          environment: 'development',
          scopes: const ['projects:read'],
          expiresAt: DateTime.now().toUtc().subtract(
            const Duration(minutes: 1),
          ),
        ),
        throwsA(isA<OAuth2ValidationException>()),
      );
    });

    test('rejects expired clients at token verification time', () async {
      final expired = OAuth2Client(
        id: 'dcfc_expired',
        tenantId: 'tenant-1',
        name: 'Expired client',
        environment: 'development',
        scopes: const ['projects:read'],
        status: 'active',
        lastFour: '1234',
        createdAt: DateTime.now().toUtc().subtract(const Duration(days: 2)),
        expiresAt: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
        secretHash: hashOAuth2ClientSecret('secret'),
      );
      await store.createClient(expired);

      await expectLater(
        service.exchangeToken(
          grantType: 'client_credentials',
          clientId: expired.id,
          clientSecret: 'secret',
        ),
        throwsA(isA<OAuth2TokenException>()),
      );
    });

    test('rejects environment mismatches before issuing tokens', () async {
      final client = await service.createClient(
        tenantId: 'tenant-1',
        name: 'Prod client',
        environment: 'production',
        scopes: const ['projects:read'],
      );

      await expectLater(
        service.exchangeToken(
          grantType: 'client_credentials',
          clientId: client.id,
          clientSecret: client.clientSecret!,
        ),
        throwsA(isA<OAuth2TokenException>()),
      );
    });
  });
}

final class _MemoryOAuth2ClientStore implements OAuth2ClientStore {
  final clients = <String, OAuth2Client>{};
  final markedUsed = <String>[];

  @override
  Future<OAuth2Client> createClient(OAuth2Client client) async {
    clients[client.id] = OAuth2Client(
      id: client.id,
      tenantId: client.tenantId,
      name: client.name,
      environment: client.environment,
      scopes: client.scopes,
      status: client.status,
      lastFour: client.lastFour,
      createdAt: client.createdAt,
      projectId: client.projectId,
      expiresAt: client.expiresAt,
      lastUsedAt: client.lastUsedAt,
      secretHash: client.secretHash,
    );
    return client;
  }

  @override
  Future<OAuth2Client?> findClient(String clientId) async => clients[clientId];

  @override
  Future<List<OAuth2Client>> listClients(String tenantId) async =>
      clients.values.where((client) => client.tenantId == tenantId).toList();

  @override
  Future<void> markUsed(String clientId) async {
    markedUsed.add(clientId);
  }

  @override
  Future<OAuth2Client?> updateClientStatus(
    String tenantId,
    String clientId,
    String status,
  ) async {
    final client = clients[clientId];
    if (client == null || client.tenantId != tenantId) return null;
    final updated = OAuth2Client(
      id: client.id,
      tenantId: client.tenantId,
      name: client.name,
      environment: client.environment,
      scopes: client.scopes,
      status: status,
      lastFour: client.lastFour,
      createdAt: client.createdAt,
      projectId: client.projectId,
      expiresAt: client.expiresAt,
      lastUsedAt: client.lastUsedAt,
      secretHash: client.secretHash,
    );
    clients[clientId] = updated;
    return updated;
  }
}
