import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

class OAuth2Controller {
  OAuth2Controller(this._service);

  final OAuth2Service _service;

  Router get router => Router()
    ..post('/token', _exchangeToken)
    ..get('/clients', _listClients)
    ..post('/clients', _createClient)
    ..patch('/clients/<clientId>/toggle', _toggleClient)
    ..delete('/clients/<clientId>', _revokeClient);

  Future<Response> _exchangeToken(Request request) async {
    try {
      final body = await _readBody(request);
      final basic = _basicCredentials(request);
      final token = await _service.exchangeToken(
        grantType: _required(body, 'grant_type'),
        clientId: basic?.clientId ?? _required(body, 'client_id'),
        clientSecret: basic?.clientSecret ?? _required(body, 'client_secret'),
      );
      return _json(token);
    } on OAuth2TokenException catch (error) {
      return _oauthError(error);
    } on FormatException catch (error) {
      return _oauthError(
        OAuth2TokenException('invalid_request', error.message),
      );
    }
  }

  Future<Response> _listClients(Request request) async {
    final tenantId = _tenantId(request);
    if (tenantId == null) return _unauthorized();
    final clients = await _service.listClients(tenantId);
    return _json({
      'clients': clients.map((client) => client.toJson()).toList(),
    });
  }

  Future<Response> _createClient(Request request) async {
    final tenantId = _tenantId(request);
    if (tenantId == null) return _unauthorized();
    try {
      final body = await _readJson(request);
      final client = await _service.createClient(
        tenantId: tenantId,
        name: body['name']?.toString() ?? body['label']?.toString() ?? '',
        projectId: body['projectId']?.toString() ?? body['project']?.toString(),
        environment: body['environment']?.toString() ?? 'development',
        scopes: _scopeList(body['scopes']),
        expiresAt: _optionalDate(body['expiresAt']),
      );
      return _json(client.toJson(includeSecret: true), status: 201);
    } on OAuth2ValidationException catch (error) {
      return _badRequest(error.message);
    } on FormatException catch (error) {
      return _badRequest(error.message);
    }
  }

  Future<Response> _toggleClient(Request request, String clientId) async {
    final tenantId = _tenantId(request);
    if (tenantId == null) return _unauthorized();
    try {
      final body = await _readJson(request);
      final enabled = body['enabled'] == true || body['enabled'] == 'true';
      final client = await _service.toggleClient(
        tenantId: tenantId,
        clientId: clientId,
        enabled: enabled,
      );
      if (client == null) return _notFound();
      return _json(client.toJson());
    } on FormatException catch (error) {
      return _badRequest(error.message);
    }
  }

  Future<Response> _revokeClient(Request request, String clientId) async {
    final tenantId = _tenantId(request);
    if (tenantId == null) return _unauthorized();
    final client = await _service.revokeClient(
      tenantId: tenantId,
      clientId: clientId,
    );
    if (client == null) return _notFound();
    return _json(client.toJson());
  }

  Response _oauthError(OAuth2TokenException error) {
    final status = error.error == 'invalid_client' ? 401 : 400;
    return _json({
      'error': error.error,
      'error_description': error.description,
    }, status: status);
  }
}

Future<Map<String, dynamic>> _readJson(Request request) async {
  final body = await request.readAsString();
  if (body.trim().isEmpty) return {};
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('JSON body must be an object.');
  }
  return decoded;
}

Future<Map<String, String>> _readBody(Request request) async {
  final contentType = request.headers['content-type'] ?? '';
  final body = await request.readAsString();
  if (body.trim().isEmpty) return {};
  if (contentType.contains('application/json')) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('JSON body must be an object.');
    }
    return decoded.map((key, value) => MapEntry(key, value.toString()));
  }
  return Uri.splitQueryString(body);
}

String _required(Map<String, String> body, String key) {
  final value = body[key]?.trim();
  if (value == null || value.isEmpty) {
    throw FormatException('$key is required.');
  }
  return value;
}

String? _tenantId(Request request) {
  final user = request.context['user'] as Map<String, dynamic>?;
  final tenantId = user?['tenant_id']?.toString().trim();
  return tenantId == null || tenantId.isEmpty ? null : tenantId;
}

List<String> _scopeList(Object? value) {
  if (value is List) {
    return value.map((scope) => scope.toString()).toList(growable: false);
  }
  final string = value?.toString() ?? '';
  return string
      .split(RegExp(r'[\s,]+'))
      .map((scope) => scope.trim())
      .where((scope) => scope.isNotEmpty)
      .toList(growable: false);
}

DateTime? _optionalDate(Object? value) {
  final string = value?.toString().trim();
  if (string == null || string.isEmpty) return null;
  return DateTime.parse(string).toUtc();
}

_BasicCredentials? _basicCredentials(Request request) {
  final auth = request.headers['authorization'];
  if (auth == null || !auth.toLowerCase().startsWith('basic ')) {
    return null;
  }
  final decoded = utf8.decode(base64.decode(auth.substring(6).trim()));
  final separator = decoded.indexOf(':');
  if (separator <= 0) {
    throw const FormatException('Invalid Basic authentication credentials.');
  }
  return _BasicCredentials(
    decoded.substring(0, separator),
    decoded.substring(separator + 1),
  );
}

Response _json(Map<String, dynamic> body, {int status = 200}) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json'},
);

Response _badRequest(String message) =>
    _json({'error': 'invalid_request', 'message': message}, status: 400);

Response _unauthorized() =>
    _json({'error': 'Authentication required'}, status: 401);

Response _notFound() =>
    _json({'error': 'OAuth2 client not found'}, status: 404);

class _BasicCredentials {
  _BasicCredentials(this.clientId, this.clientSecret);
  final String clientId;
  final String clientSecret;
}
