import 'dart:convert';

import 'package:crypto/crypto.dart';

const dcfOAuth2Audience = 'dartcloudfunctions-api';

class OAuth2TokenClaims {
  OAuth2TokenClaims({
    required this.clientId,
    required this.tenantId,
    required this.environment,
    required this.scopes,
    required this.issuedAt,
    required this.expiresAt,
    this.projectId,
    required this.payload,
  });

  final String clientId;
  final String tenantId;
  final String environment;
  final List<String> scopes;
  final DateTime issuedAt;
  final DateTime expiresAt;
  final String? projectId;
  final Map<String, dynamic> payload;

  bool hasScope(String scope) => scopes.contains(scope);
}

class OAuth2JwtException implements Exception {
  OAuth2JwtException(this.message);
  final String message;

  @override
  String toString() => message;
}

class OAuth2JwtCodec {
  OAuth2JwtCodec({
    required String secret,
    required String issuer,
    this.audience = dcfOAuth2Audience,
  }) : _secret = secret.trim(),
       issuer = issuer.trim() {
    if (_secret.isEmpty) {
      throw ArgumentError.value(secret, 'secret', 'must not be empty');
    }
    if (issuer.trim().isEmpty) {
      throw ArgumentError.value(issuer, 'issuer', 'must not be empty');
    }
  }

  final String _secret;
  final String issuer;
  final String audience;

  String issue({
    required String clientId,
    required String tenantId,
    required String environment,
    required List<String> scopes,
    String? projectId,
    Duration lifetime = const Duration(hours: 1),
    DateTime? now,
  }) {
    final issuedAt = (now ?? DateTime.now().toUtc()).toUtc();
    final expiresAt = issuedAt.add(lifetime);
    final payload = <String, dynamic>{
      'iss': issuer,
      'aud': audience,
      'sub': clientId,
      'clientId': clientId,
      'tenantId': tenantId,
      'environment': environment,
      'scopes': scopes,
      'scope': scopes.join(' '),
      'token_type': 'client_credentials',
      'iat': issuedAt.millisecondsSinceEpoch ~/ 1000,
      'exp': expiresAt.millisecondsSinceEpoch ~/ 1000,
      if (projectId != null && projectId.isNotEmpty) 'projectId': projectId,
    };

    final header = {'alg': 'HS256', 'typ': 'JWT'};
    final encodedHeader = _base64UrlJson(header);
    final encodedPayload = _base64UrlJson(payload);
    final signature = _signature('$encodedHeader.$encodedPayload');
    return '$encodedHeader.$encodedPayload.$signature';
  }

  OAuth2TokenClaims verify(String token, {DateTime? now}) {
    final parts = token.split('.');
    if (parts.length != 3) {
      throw OAuth2JwtException('Invalid JWT format');
    }

    final expectedSignature = _signature('${parts[0]}.${parts[1]}');
    if (expectedSignature != parts[2]) {
      throw OAuth2JwtException('Invalid JWT signature');
    }

    final header = _decodeJson(parts[0]);
    if (header['alg'] != 'HS256') {
      throw OAuth2JwtException('Unsupported JWT algorithm');
    }

    final payload = _decodeJson(parts[1]);
    if (payload['iss'] != issuer) {
      throw OAuth2JwtException('Invalid JWT issuer');
    }
    final aud = payload['aud'];
    if (aud is List) {
      if (!aud.contains(audience)) {
        throw OAuth2JwtException('Invalid JWT audience');
      }
    } else if (aud != audience) {
      throw OAuth2JwtException('Invalid JWT audience');
    }
    if (payload['token_type'] != 'client_credentials') {
      throw OAuth2JwtException('Invalid token type');
    }

    final exp = _intClaim(payload['exp'], 'exp');
    final issuedAt = _intClaim(payload['iat'], 'iat');
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(
      exp * 1000,
      isUtc: true,
    );
    if (!(now ?? DateTime.now().toUtc()).toUtc().isBefore(expiresAt)) {
      throw OAuth2JwtException('JWT has expired');
    }

    final clientId = _stringClaim(payload['sub'], 'sub');
    final tenantId = _stringClaim(payload['tenantId'], 'tenantId');
    final environment = _stringClaim(payload['environment'], 'environment');
    final scopes = _scopes(payload);
    if (scopes.isEmpty) {
      throw OAuth2JwtException('JWT is missing scopes');
    }

    return OAuth2TokenClaims(
      clientId: clientId,
      tenantId: tenantId,
      environment: environment,
      projectId: payload['projectId']?.toString(),
      scopes: scopes,
      issuedAt: DateTime.fromMillisecondsSinceEpoch(
        issuedAt * 1000,
        isUtc: true,
      ),
      expiresAt: expiresAt,
      payload: payload,
    );
  }

  String _signature(String signingInput) {
    final key = utf8.encode(_secret);
    final bytes = utf8.encode(signingInput);
    return base64Url
        .encode(Hmac(sha256, key).convert(bytes).bytes)
        .replaceAll('=', '');
  }
}

String _base64UrlJson(Map<String, dynamic> json) =>
    base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

Map<String, dynamic> _decodeJson(String value) {
  final normalized = base64Url.normalize(value);
  final decoded = utf8.decode(base64Url.decode(normalized));
  final json = jsonDecode(decoded);
  if (json is! Map<String, dynamic>) {
    throw OAuth2JwtException('Invalid JWT JSON payload');
  }
  return json;
}

String _stringClaim(Object? value, String name) {
  final string = value?.toString().trim();
  if (string == null || string.isEmpty) {
    throw OAuth2JwtException('JWT is missing $name');
  }
  return string;
}

int _intClaim(Object? value, String name) {
  if (value is int) return value;
  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed == null) {
    throw OAuth2JwtException('JWT is missing numeric $name');
  }
  return parsed;
}

List<String> _scopes(Map<String, dynamic> payload) {
  final rawScopes = payload['scopes'];
  if (rawScopes is List) {
    return rawScopes.map((scope) => scope.toString()).toList(growable: false);
  }
  final rawScope = payload['scope']?.toString() ?? '';
  return rawScope
      .split(RegExp(r'\s+'))
      .map((scope) => scope.trim())
      .where((scope) => scope.isNotEmpty)
      .toList(growable: false);
}
