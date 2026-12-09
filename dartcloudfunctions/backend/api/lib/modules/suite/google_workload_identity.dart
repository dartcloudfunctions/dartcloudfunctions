import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:jose/jose.dart';

class WorkloadKeysUnavailable implements Exception {}

/// Authenticates only the configured Google workload, never a browser identity.
/// The trust roots are fixed; JWT jku/x5u/jwk headers cannot select a key source.
class GoogleWorkloadIdentity {
  GoogleWorkloadIdentity({
    required this.audience,
    required this.subject,
    required this.email,
    http.Client Function()? clientFactory,
    DateTime Function()? clock,
  }) : clientFactory = clientFactory ?? http.Client.new,
       clock = clock ?? DateTime.now {
    final uri = Uri.tryParse(audience);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.origin != audience ||
        !RegExp(r'^\d{10,30}$').hasMatch(subject) ||
        !RegExp(
          r'^[a-z0-9-]+@[a-z0-9-]+\.iam\.gserviceaccount\.com$',
        ).hasMatch(email)) {
      throw ArgumentError(
        'Exact HTTPS audience and workload identity required',
      );
    }
  }

  final String audience;
  final String subject;
  final String email;
  final http.Client Function() clientFactory;
  final DateTime Function() clock;
  Map<String, JsonWebKey> _keys = {};
  DateTime? _expires;
  DateTime? _lastAttempt;
  Future<void>? _refreshing;

  Future<bool> verify(String token) async {
    try {
      if (token.length > 8192 || token.split('.').length != 3) return false;
      final header = jsonDecode(
        utf8.decode(
          base64Url.decode(base64Url.normalize(token.split('.').first)),
        ),
      );
      if (header is! Map ||
          header['alg'] != 'RS256' ||
          header['kid'] is! String ||
          (header['kid'] as String).length > 200 ||
          header.keys.any((key) => !['alg', 'kid', 'typ'].contains(key)))
        return false;
      var now = clock().toUtc();
      if (_expires == null ||
          !now.isBefore(_expires!) ||
          !_keys.containsKey(header['kid'])) {
        final pending = _refreshing;
        if (pending != null) {
          await pending;
        } else if (_lastAttempt == null ||
            now.difference(_lastAttempt!) >= const Duration(seconds: 30)) {
          _lastAttempt = now;
          final future = _refresh();
          _refreshing = future;
          try {
            await future;
          } finally {
            _refreshing = null;
          }
        }
      }
      now = clock().toUtc();
      final key = _keys[header['kid']];
      if (_expires == null || !now.isBefore(_expires!))
        throw WorkloadKeysUnavailable();
      if (key == null) return false;
      final store = JsonWebKeyStore()..addKey(key);
      final claims = (await JsonWebSignature.fromCompactSerialization(
        token,
      ).getPayload(store, allowedAlgorithms: ['RS256'])).jsonContent;
      final seconds = now.millisecondsSinceEpoch ~/ 1000;
      if (claims is! Map ||
          ![
            'https://accounts.google.com',
            'accounts.google.com',
          ].contains(claims['iss']) ||
          claims['aud'] != audience ||
          claims['sub'] != subject ||
          claims['email'] != email ||
          claims['email_verified'] != true ||
          claims['exp'] is! int ||
          claims['iat'] is! int)
        return false;
      final expiry = claims['exp'] as int;
      final issued = claims['iat'] as int;
      return expiry > seconds &&
          issued <= seconds + 30 &&
          issued >= seconds - 3630 &&
          expiry > issued &&
          expiry - issued <= 3600 &&
          (claims['nbf'] == null ||
              (claims['nbf'] is int && claims['nbf'] <= seconds));
    } on WorkloadKeysUnavailable {
      rethrow;
    } catch (_) {
      // Exceptions from token parsing/signatures never contain public details.
      return false;
    }
  }

  Future<void> _refresh() async {
    final client = clientFactory();
    try {
      final keys = await (() async {
        final request = http.Request(
          'GET',
          Uri.parse('https://www.googleapis.com/oauth2/v3/certs'),
        )..followRedirects = false;
        final response = await client.send(request);
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > 65536) {
          await response.stream.listen((_) {}).cancel();
          throw const FormatException('Workload keys unavailable');
        }
        final bytes = <int>[];
        await for (final chunk in response.stream) {
          if (bytes.length + chunk.length > 65536)
            throw const FormatException('Key response too large');
          bytes.addAll(chunk);
        }
        final data = jsonDecode(utf8.decode(bytes));
        if (data is! Map ||
            data['keys'] is! List ||
            (data['keys'] as List).length > 20) {
          throw const FormatException('Invalid workload keys');
        }
        final result = <String, JsonWebKey>{};
        for (final raw in data['keys'] as List) {
          if (raw is! Map ||
              raw['kty'] != 'RSA' ||
              raw['alg'] != 'RS256' ||
              raw['use'] != 'sig' ||
              raw['kid'] is! String ||
              raw['n'] is! String ||
              raw['e'] is! String ||
              result.containsKey(raw['kid'])) {
            throw const FormatException('Invalid workload key');
          }
          // Copy only public RSA verification parameters, never key URLs/private material.
          result[raw['kid'] as String] = JsonWebKey.fromJson({
            'kty': 'RSA',
            'alg': 'RS256',
            'use': 'sig',
            'kid': raw['kid'],
            'n': raw['n'],
            'e': raw['e'],
          });
        }
        if (result.isEmpty) throw const FormatException('No workload keys');
        return result;
      })().timeout(const Duration(seconds: 3));
      _keys = keys;
      _expires = clock().toUtc().add(const Duration(minutes: 10));
    } catch (_) {
      throw WorkloadKeysUnavailable();
    } finally {
      client.close();
    }
  }
}
