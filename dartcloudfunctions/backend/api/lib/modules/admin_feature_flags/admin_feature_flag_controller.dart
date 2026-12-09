import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/intellitoggle_admin_client.dart';
import 'package:ds_shelf/ds_shelf.dart';

class AdminFeatureFlagController {
  final AdminFeatureFlagService _service;

  AdminFeatureFlagController(this._service);

  Future<Response> listFlags(Request request) async {
    try {
      final result = await _service.listFlags(
        environment: request.url.queryParameters['environment'],
      );
      return _json(result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> getFlag(Request request, String flagKey) async {
    try {
      final result = await _service.getFlag(
        flagKey,
        environment: request.url.queryParameters['environment'],
      );
      return _json(result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> updateFlag(Request request, String flagKey) async {
    if (!_canWrite(request)) {
      return _json({
        'error': 'Forbidden',
        'message': 'Admin write access is required.',
      }, statusCode: 403);
    }

    try {
      final body = await request.readAsString();
      final payload = body.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(body) as Map<String, dynamic>;
      final result = await _service.updateFlag(
        flagKey,
        payload,
        environment: request.url.queryParameters['environment'],
      );
      return _json(result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> evaluateFlag(Request request, String flagKey) async {
    try {
      final body = await request.readAsString();
      final payload = body.trim().isEmpty
          ? <String, dynamic>{}
          : jsonDecode(body) as Map<String, dynamic>;
      final result = await _service.evaluateFlag(
        flagKey,
        payload,
        environment: request.url.queryParameters['environment'],
      );
      return _json(result);
    } catch (e) {
      return _error(e);
    }
  }

  Future<Response> bootstrapFlags(Request request) async {
    if (!_canWrite(request)) {
      return _json({
        'error': 'Forbidden',
        'message': 'Admin write access is required.',
      }, statusCode: 403);
    }

    try {
      final result = await _service.bootstrapMissingFlags(
        environment: request.url.queryParameters['environment'],
      );
      return _json(result);
    } catch (e) {
      return _error(e);
    }
  }

  bool _canWrite(Request request) {
    final role = request.context['role']?.toString().trim().toLowerCase();
    return role == 'admin' || role == 'super_user';
  }

  Response _error(Object e) {
    if (e is ArgumentError) {
      return _json({
        'error': 'Invalid request',
        'message': e.message.toString(),
      }, statusCode: 400);
    }

    if (e is IntelliToggleAdminClientException) {
      return _json({
        'error': 'IntelliToggle request failed',
        'message': e.message,
        if (e.details != null) 'details': e.details,
      }, statusCode: e.statusCode == 503 ? 503 : 502);
    }

    return _json({
      'error': 'Internal server error',
      'message': e.toString(),
    }, statusCode: 500);
  }

  Response _json(Object body, {int statusCode = 200}) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
