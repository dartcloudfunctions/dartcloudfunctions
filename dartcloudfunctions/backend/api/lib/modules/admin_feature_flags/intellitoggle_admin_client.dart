import 'dart:async';
import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

class IntelliToggleAdminClientException implements Exception {
  final String message;
  final int? statusCode;
  final Object? details;

  const IntelliToggleAdminClientException(
    this.message, {
    this.statusCode,
    this.details,
  });

  @override
  String toString() =>
      'IntelliToggleAdminClientException($statusCode): $message';
}

class IntelliToggleAdminClient {
  static const _runtimeScopes = 'flags:read flags:evaluate projects:read';
  static const _writeScopes =
      'flags:read flags:write flags:evaluate projects:read';

  final AppConfiguration config;
  final http.Client httpClient;

  final Map<String, String> _accessTokens = {};
  final Map<String, DateTime> _tokenExpiresAt = {};

  IntelliToggleAdminClient({required this.config, http.Client? httpClient})
    : httpClient = httpClient ?? http.Client();

  Future<Map<String, dynamic>> listFlags({String? environment}) async {
    final projectId = config.intelliToggleProjectId.trim();
    final path = projectId.isEmpty
        ? '/api/v1/flags'
        : '/api/v1/flags/projects/${Uri.encodeComponent(projectId)}/flags';

    final response = await _send('GET', path, environment: environment);
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> getFlag(
    String flagKey, {
    String? environment,
  }) async {
    final projectId = config.intelliToggleProjectId.trim();
    final encodedKey = Uri.encodeComponent(flagKey);
    final path = projectId.isEmpty
        ? '/api/v1/flags/$encodedKey'
        : '/api/v1/flags/projects/${Uri.encodeComponent(projectId)}/flags/$encodedKey';

    final response = await _send('GET', path, environment: environment);
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> createFlag(
    Map<String, dynamic> body, {
    String? environment,
  }) async {
    final projectId = config.intelliToggleProjectId.trim();
    final path = projectId.isEmpty
        ? '/api/v1/flags'
        : '/api/v1/flags/projects/${Uri.encodeComponent(projectId)}/flags';

    final response = await _send(
      'POST',
      path,
      environment: environment,
      body: body,
      requiresWrite: true,
    );
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> updateFlag(
    String flagKey,
    Map<String, dynamic> body, {
    String? environment,
  }) async {
    final projectId = config.intelliToggleProjectId.trim();
    final encodedKey = Uri.encodeComponent(flagKey);
    final path = projectId.isEmpty
        ? '/api/v1/flags/$encodedKey'
        : '/api/v1/flags/projects/${Uri.encodeComponent(projectId)}/flags/$encodedKey';

    final response = await _send(
      'PATCH',
      path,
      environment: environment,
      body: body,
      requiresWrite: true,
    );
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> setFlagEnabled(
    String flagKey,
    bool enabled, {
    String? environment,
  }) async {
    final projectId = config.intelliToggleProjectId.trim();
    final encodedKey = Uri.encodeComponent(flagKey);
    final action = enabled ? 'enable' : 'disable';
    final path = projectId.isEmpty
        ? '/api/v1/flags/$encodedKey/$action'
        : '/api/v1/flags/projects/${Uri.encodeComponent(projectId)}/flags/$encodedKey/$action';

    final response = await _send(
      'POST',
      path,
      environment: environment,
      requiresWrite: true,
    );
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> evaluateFlag(
    String flagKey,
    Map<String, dynamic> body, {
    String? environment,
  }) async {
    final encodedKey = Uri.encodeComponent(flagKey);
    final response = await _send(
      'POST',
      '/api/v1/flags/$encodedKey/evaluate',
      environment: environment,
      body: body,
    );
    return _decodeObject(response);
  }

  Future<http.Response> _send(
    String method,
    String path, {
    String? environment,
    Map<String, dynamic>? body,
    bool requiresWrite = false,
  }) async {
    final token = await _token(requiresWrite: requiresWrite);
    final uri = _uri(path);
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'X-Tenant-ID': config.intelliToggleTenantId,
      'X-Environment': _resolveEnvironment(environment),
    };
    final encodedBody = body == null ? null : jsonEncode(body);

    final response = switch (method) {
      'GET' => await httpClient.get(uri, headers: headers),
      'POST' => await httpClient.post(uri, headers: headers, body: encodedBody),
      'PATCH' => await httpClient.patch(
        uri,
        headers: headers,
        body: encodedBody,
      ),
      'DELETE' => await httpClient.delete(uri, headers: headers),
      _ => throw ArgumentError('Unsupported method: $method'),
    };

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw IntelliToggleAdminClientException(
        'IntelliToggle API request failed',
        statusCode: response.statusCode,
        details: _tryDecode(response.body),
      );
    }

    return response;
  }

  Future<String> _token({required bool requiresWrite}) async {
    final now = DateTime.now().toUtc();
    final adminClientId = config.intelliToggleAdminClientId.trim();
    final adminClientSecret = config.intelliToggleAdminClientSecret.trim();
    final useAdminClient =
        requiresWrite ||
        (adminClientId.isNotEmpty && adminClientSecret.isNotEmpty);
    final cacheKey = useAdminClient ? 'admin' : 'runtime';

    final cachedToken = _accessTokens[cacheKey];
    final cachedExpiry = _tokenExpiresAt[cacheKey];
    if (cachedToken != null &&
        cachedExpiry != null &&
        cachedExpiry.isAfter(now.add(const Duration(seconds: 30)))) {
      return cachedToken;
    }

    final clientId = useAdminClient
        ? adminClientId
        : config.intelliToggleClientId.trim();
    final clientSecret = useAdminClient
        ? adminClientSecret
        : config.intelliToggleClientSecret.trim();
    if (clientId.isEmpty || clientSecret.isEmpty) {
      throw const IntelliToggleAdminClientException(
        'IntelliToggle OAuth client is not configured. Set the runtime client for read operations and the admin client for write operations.',
        statusCode: 503,
      );
    }

    final response = await httpClient.post(
      _uri('/api/v1/oauth/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'client_credentials',
        'client_id': clientId,
        'client_secret': clientSecret,
        'scope': useAdminClient ? _writeScopes : _runtimeScopes,
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw IntelliToggleAdminClientException(
        'IntelliToggle token request failed',
        statusCode: response.statusCode,
        details: _tryDecode(response.body),
      );
    }

    final payload = _decodeObject(response);
    final accessToken = payload['access_token']?.toString();
    if (accessToken == null || accessToken.isEmpty) {
      throw IntelliToggleAdminClientException(
        'IntelliToggle token response did not include access_token',
        statusCode: response.statusCode,
        details: payload,
      );
    }

    final expiresIn =
        int.tryParse(payload['expires_in']?.toString() ?? '') ?? 300;
    _accessTokens[cacheKey] = accessToken;
    _tokenExpiresAt[cacheKey] = now.add(Duration(seconds: expiresIn));
    return accessToken;
  }

  Uri _uri(String path) {
    final base = Uri.parse(config.intelliToggleApiUrl);
    final normalizedPath =
        '${base.path.replaceFirst(RegExp(r'/+$'), '')}/${path.replaceFirst(RegExp(r'^/+'), '')}';
    return base.replace(path: normalizedPath);
  }

  String _resolveEnvironment(String? environment) {
    final explicit = environment?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    return config.intelliToggleEnvironment;
  }

  Map<String, dynamic> _decodeObject(http.Response response) {
    final decoded = _tryDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
    if (decoded is List) {
      return {'data': decoded};
    }
    return <String, dynamic>{};
  }

  Object? _tryDecode(String body) {
    if (body.trim().isEmpty) {
      return null;
    }
    try {
      return jsonDecode(body);
    } catch (_) {
      return body;
    }
  }
}
