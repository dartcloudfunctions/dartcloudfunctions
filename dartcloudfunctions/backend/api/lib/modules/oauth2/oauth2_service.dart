import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_jwt.dart';

const dcfOAuth2Scopes = {
  'projects:read',
  'projects:write',
  'functions:read',
  'functions:write',
  'deployments:read',
  'deployments:write',
  'integrations:read',
  'integrations:write',
  'uploads:write',
};

class OAuth2Client {
  OAuth2Client({
    required this.id,
    required this.tenantId,
    required this.name,
    required this.environment,
    required this.scopes,
    required this.status,
    required this.lastFour,
    required this.createdAt,
    this.projectId,
    this.expiresAt,
    this.lastUsedAt,
    this.clientSecret,
    this.secretHash,
  });

  final String id;
  final String tenantId;
  final String name;
  final String environment;
  final List<String> scopes;
  final String status;
  final String lastFour;
  final DateTime createdAt;
  final String? projectId;
  final DateTime? expiresAt;
  final DateTime? lastUsedAt;
  final String? clientSecret;
  final String? secretHash;

  bool get enabled => status == 'active';

  Map<String, dynamic> toJson({bool includeSecret = false}) => {
    'id': id,
    'clientId': id,
    'tenantId': tenantId,
    'name': name,
    'label': name,
    'projectId': projectId,
    'environment': environment,
    'scopes': scopes,
    'status': status,
    'enabled': enabled,
    'lastFour': lastFour,
    'createdAt': createdAt.toIso8601String(),
    'expiresAt': expiresAt?.toIso8601String(),
    'lastUsedAt': lastUsedAt?.toIso8601String(),
    if (includeSecret && clientSecret != null) 'clientSecret': clientSecret,
  };

  static OAuth2Client fromRow(Map<String, dynamic> row) {
    final scopesValue = row['scopes'];
    final List<String> scopes;
    if (scopesValue is List) {
      scopes = scopesValue.map((scope) => scope.toString()).toList();
    } else {
      final decoded = jsonDecode(scopesValue?.toString() ?? '[]');
      scopes = decoded is List
          ? decoded.map((scope) => scope.toString()).toList()
          : <String>[];
    }

    return OAuth2Client(
      id: row['id'].toString(),
      tenantId: row['tenant_id'].toString(),
      name: row['name']?.toString() ?? 'OAuth2 Client',
      environment: row['environment']?.toString() ?? 'development',
      scopes: scopes,
      status: row['status']?.toString() ?? 'active',
      lastFour: row['last_four']?.toString() ?? '',
      createdAt: _asDateTime(row['created_at']) ?? DateTime.now().toUtc(),
      projectId: _nullableString(row['project_id']),
      expiresAt: _asDateTime(row['expires_at']),
      lastUsedAt: _asDateTime(row['last_used_at']),
      secretHash: row['secret_hash']?.toString(),
    );
  }
}

abstract interface class OAuth2ClientStore {
  Future<List<OAuth2Client>> listClients(String tenantId);
  Future<OAuth2Client> createClient(OAuth2Client client);
  Future<OAuth2Client?> findClient(String clientId);
  Future<OAuth2Client?> updateClientStatus(
    String tenantId,
    String clientId,
    String status,
  );
  Future<void> markUsed(String clientId);
}

class PostgresOAuth2ClientStore implements OAuth2ClientStore {
  PostgresOAuth2ClientStore(this.pool);

  final PostgresPool pool;

  @override
  Future<List<OAuth2Client>> listClients(String tenantId) async {
    final rows = await pool.queryApp(
      '''
      SELECT *
      FROM public.oauth2_clients
      WHERE tenant_id = @tenantId
      ORDER BY created_at DESC
      ''',
      substitutionValues: {'tenantId': tenantId},
    );
    return rows.map(OAuth2Client.fromRow).toList(growable: false);
  }

  @override
  Future<OAuth2Client> createClient(OAuth2Client client) async {
    await pool.queryApp(
      '''
      INSERT INTO public.oauth2_clients (
        id, tenant_id, project_id, name, environment, scopes, secret_hash,
        last_four, status, expires_at, created_at, last_used_at
      ) VALUES (
        @id, @tenantId, @projectId, @name, @environment, @scopes, @secretHash,
        @lastFour, @status, @expiresAt, @createdAt, @lastUsedAt
      )
      ''',
      substitutionValues: {
        'id': client.id,
        'tenantId': client.tenantId,
        'projectId': client.projectId,
        'name': client.name,
        'environment': client.environment,
        'scopes': jsonEncode(client.scopes),
        'secretHash': client.secretHash,
        'lastFour': client.lastFour,
        'status': client.status,
        'expiresAt': client.expiresAt,
        'createdAt': client.createdAt,
        'lastUsedAt': client.lastUsedAt,
      },
    );
    return client;
  }

  @override
  Future<OAuth2Client?> findClient(String clientId) async {
    final rows = await pool.queryApp(
      '''
      SELECT *
      FROM public.oauth2_clients
      WHERE id = @clientId
      LIMIT 1
      ''',
      substitutionValues: {'clientId': clientId},
    );
    if (rows.isEmpty) return null;
    return OAuth2Client.fromRow(rows.first);
  }

  @override
  Future<OAuth2Client?> updateClientStatus(
    String tenantId,
    String clientId,
    String status,
  ) async {
    final rows = await pool.queryApp(
      '''
      UPDATE public.oauth2_clients
      SET status = @status
      WHERE tenant_id = @tenantId AND id = @clientId
      RETURNING *
      ''',
      substitutionValues: {
        'tenantId': tenantId,
        'clientId': clientId,
        'status': status,
      },
    );
    if (rows.isEmpty) return null;
    return OAuth2Client.fromRow(rows.first);
  }

  @override
  Future<void> markUsed(String clientId) async {
    await pool.queryApp(
      '''
      UPDATE public.oauth2_clients
      SET last_used_at = @lastUsedAt
      WHERE id = @clientId
      ''',
      substitutionValues: {
        'clientId': clientId,
        'lastUsedAt': DateTime.now().toUtc(),
      },
    );
  }
}

class OAuth2Service {
  OAuth2Service({
    required OAuth2ClientStore store,
    required OAuth2JwtCodec jwtCodec,
    this.tokenLifetime = const Duration(hours: 1),
    String environment = 'development',
  }) : _store = store,
       _jwtCodec = jwtCodec,
       _environment = environment.trim().isEmpty
           ? 'development'
           : environment.trim().toLowerCase();

  final OAuth2ClientStore _store;
  final OAuth2JwtCodec _jwtCodec;
  final Duration tokenLifetime;
  final String _environment;

  Future<List<OAuth2Client>> listClients(String tenantId) =>
      _store.listClients(tenantId);

  Future<OAuth2Client> createClient({
    required String tenantId,
    required String name,
    String? projectId,
    required String environment,
    required List<String> scopes,
    DateTime? expiresAt,
  }) {
    final normalizedScopes = normalizeScopes(scopes);
    if (normalizedScopes.isEmpty) {
      throw OAuth2ValidationException('At least one scope is required.');
    }
    final now = DateTime.now().toUtc();
    if (expiresAt != null && !expiresAt.toUtc().isAfter(now)) {
      throw OAuth2ValidationException('Expiry Date must be in the future.');
    }
    final clientSecret = _randomToken('dcfs');
    final client = OAuth2Client(
      id: _randomToken('dcfc'),
      tenantId: tenantId,
      name: name.trim().isEmpty ? 'OAuth2 Client' : name.trim(),
      projectId: _nullableString(projectId),
      environment: _normalizeEnvironment(environment),
      scopes: normalizedScopes,
      status: 'active',
      lastFour: clientSecret.substring(clientSecret.length - 4),
      createdAt: now,
      expiresAt: expiresAt?.toUtc(),
      clientSecret: clientSecret,
      secretHash: hashOAuth2ClientSecret(clientSecret),
    );
    return _store.createClient(client);
  }

  Future<OAuth2Client?> toggleClient({
    required String tenantId,
    required String clientId,
    required bool enabled,
  }) {
    return _store.updateClientStatus(
      tenantId,
      clientId,
      enabled ? 'active' : 'disabled',
    );
  }

  Future<OAuth2Client?> revokeClient({
    required String tenantId,
    required String clientId,
  }) {
    return _store.updateClientStatus(tenantId, clientId, 'revoked');
  }

  Future<Map<String, dynamic>> exchangeToken({
    required String grantType,
    required String clientId,
    required String clientSecret,
  }) async {
    if (grantType != 'client_credentials') {
      throw OAuth2TokenException(
        'unsupported_grant_type',
        'Only client_credentials grant_type is supported.',
      );
    }
    final client = await _store.findClient(clientId);
    if (client == null ||
        client.status != 'active' ||
        client.secretHash != hashOAuth2ClientSecret(clientSecret)) {
      throw OAuth2TokenException(
        'invalid_client',
        'Invalid client credentials.',
      );
    }
    if (client.expiresAt != null &&
        !DateTime.now().toUtc().isBefore(client.expiresAt!)) {
      throw OAuth2TokenException(
        'invalid_client',
        'OAuth2 client has expired.',
      );
    }
    if (client.environment != _environment) {
      throw OAuth2TokenException(
        'invalid_client',
        'OAuth2 client is not valid for this environment.',
      );
    }

    final accessToken = _jwtCodec.issue(
      clientId: client.id,
      tenantId: client.tenantId,
      projectId: client.projectId,
      environment: client.environment,
      scopes: client.scopes,
      lifetime: tokenLifetime,
    );
    await _store.markUsed(client.id);
    return {
      'access_token': accessToken,
      'token_type': 'Bearer',
      'expires_in': tokenLifetime.inSeconds,
      'scope': client.scopes.join(' '),
    };
  }

  Future<OAuth2TokenClaims> verifyRequestToken(String token) async {
    final claims = _jwtCodec.verify(token);
    if (claims.environment != _environment) {
      throw OAuth2JwtException(
        'OAuth2 token is not valid for this environment',
      );
    }
    final client = await _store.findClient(claims.clientId);
    if (client == null ||
        client.tenantId != claims.tenantId ||
        client.status != 'active') {
      throw OAuth2JwtException('OAuth2 client is not active');
    }
    if (client.expiresAt != null &&
        !DateTime.now().toUtc().isBefore(client.expiresAt!)) {
      throw OAuth2JwtException('OAuth2 client has expired');
    }
    return claims;
  }
}

class OAuth2TokenException implements Exception {
  OAuth2TokenException(this.error, this.description);
  final String error;
  final String description;

  @override
  String toString() => '$error: $description';
}

class OAuth2ValidationException implements Exception {
  OAuth2ValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

List<String> normalizeScopes(Iterable<Object?> scopes) {
  final normalized = <String>{};
  for (final rawScope in scopes) {
    final scope = rawScope?.toString().trim().toLowerCase();
    if (scope == null || scope.isEmpty) continue;
    if (!dcfOAuth2Scopes.contains(scope)) {
      throw OAuth2ValidationException('Unsupported OAuth2 scope: $scope');
    }
    normalized.add(scope);
  }
  return normalized.toList(growable: false)..sort();
}

String hashOAuth2ClientSecret(String clientSecret) =>
    sha256.convert(utf8.encode(clientSecret)).toString();

String _randomToken(String prefix) {
  final random = Random.secure();
  final bytes = List<int>.generate(24, (_) => random.nextInt(256));
  return '${prefix}_${base64Url.encode(bytes).replaceAll('=', '')}';
}

String _normalizeEnvironment(String environment) {
  final normalized = environment.trim().toLowerCase();
  if (normalized.isEmpty) return 'development';
  if (normalized != 'development' && normalized != 'production') {
    throw OAuth2ValidationException(
      'Integration Environment must be development or production.',
    );
  }
  return normalized;
}

String? _nullableString(Object? value) {
  final string = value?.toString().trim();
  return string == null || string.isEmpty ? null : string;
}

DateTime? _asDateTime(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value.toUtc();
  return DateTime.tryParse(value.toString())?.toUtc();
}
