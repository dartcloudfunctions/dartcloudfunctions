import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

class NotificationRouter {
  final PostgresPool dbPool;
  final AppConfiguration config;
  late final PostgresNotificationRepository _repository;
  late final NotificationService _service;

  NotificationRouter(this.dbPool, this.config) {
    _repository = PostgresNotificationRepository(dbPool);
    _service = NotificationService(
      _repository,
      projectId: config.firebaseProjectId,
      serviceAccountEmail: config.workloadIdentityServiceAccountEmail,
      emailService: BrevoEmailService(
        apiKey: config.enterpriseSubmissionApiKey,
      ),
    );
  }

  static NotificationRouter create(PostgresPool pool, AppConfiguration config) {
    return NotificationRouter(pool, config);
  }

  Router get router {
    final router = Router();

    // Auth is already applied by the server-level _conditionalAuthMiddleware
    // in server.dart for all non-public paths. Adding it here would double the
    // Firebase token verification and ensureUserTenant DB round-trips.
    router
      ..get('/', _handleGetSettings)
      ..put('/', _handleUpdateSettings)
      ..get('/inbox', _handleGetInbox)
      ..post('/inbox/read-all', _handleReadAll)
      ..post('/inbox/<notificationId>/read', _handleReadOne)
      ..get('/push-tokens', _handleListPushTokens)
      ..post('/push-tokens', _handleRegisterPushToken)
      ..delete('/push-tokens/<deviceId>', _handleDeletePushToken);

    return router;
  }

  Future<Response> _handleGetSettings(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final settings = await _repository.getSettings(tenantId);
      return _jsonResponse(settings.toJson());
    } catch (e) {
      print('Error fetching notifications: $e');
      return _errorResponse(e, fallbackError: 'Fetch failed');
    }
  }

  Future<Response> _handleUpdateSettings(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final payload = await request.readAsString();
      if (payload.isEmpty) {
        return Response.badRequest(body: 'Missing body');
      }

      final settings = NotificationSettings.fromJson(
        jsonDecode(payload) as Map<String, dynamic>,
      );
      await _repository.updateSettings(tenantId, settings);
      return _jsonResponse({'message': 'Notification settings saved'});
    } catch (e) {
      print('Error updating notifications: $e');
      return _errorResponse(e, fallbackError: 'Update failed');
    }
  }

  Future<Response> _handleGetInbox(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      final limit =
          int.tryParse(request.url.queryParameters['limit'] ?? '') ?? 20;
      final unreadOnly =
          request.url.queryParameters['unread_only']?.toLowerCase() == 'true';

      final inbox = await _service.listInbox(
        tenantId: tenantId,
        userId: userId,
        limit: limit.clamp(1, 100),
        unreadOnly: unreadOnly,
      );
      return _jsonResponse(inbox.toJson());
    } catch (e) {
      print('Error fetching inbox: $e');
      return _errorResponse(e, fallbackError: 'Inbox fetch failed');
    }
  }

  Future<Response> _handleReadOne(
    Request request,
    String notificationId,
  ) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      await _service.markNotificationRead(
        tenantId: tenantId,
        userId: userId,
        notificationId: notificationId,
      );
      return _jsonResponse({'message': 'Notification marked as read'});
    } catch (e) {
      print('Error marking notification as read: $e');
      return _errorResponse(e, fallbackError: 'Read failed');
    }
  }

  Future<Response> _handleReadAll(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      await _service.markAllNotificationsRead(
        tenantId: tenantId,
        userId: userId,
      );
      return _jsonResponse({'message': 'All notifications marked as read'});
    } catch (e) {
      print('Error marking all notifications as read: $e');
      return _errorResponse(e, fallbackError: 'Read all failed');
    }
  }

  Future<Response> _handleListPushTokens(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      final tokens = await _service.listDeviceTokens(
        tenantId: tenantId,
        userId: userId,
      );
      return _jsonResponse({
        'items': tokens.map((item) => item.toJson()).toList(),
      });
    } catch (e) {
      print('Error listing push tokens: $e');
      return _errorResponse(e, fallbackError: 'Push token fetch failed');
    }
  }

  Future<Response> _handleRegisterPushToken(Request request) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;

      final deviceId = payload['device_id']?.toString();
      final token = payload['token']?.toString();
      if (deviceId == null ||
          deviceId.isEmpty ||
          token == null ||
          token.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'device_id and token are required'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      await _service.registerDeviceToken(
        tenantId: tenantId,
        userId: userId,
        deviceId: deviceId,
        token: token,
        platform: payload['platform']?.toString() ?? 'web',
        deviceName: payload['device_name']?.toString(),
        deviceType: payload['device_type']?.toString(),
        endpoint: payload['endpoint']?.toString(),
        userAgent:
            payload['user_agent']?.toString() ??
            request.headers['user-agent']?.toString(),
      );

      return _jsonResponse({'message': 'Push token registered'});
    } catch (e) {
      print('Error registering push token: $e');
      return _errorResponse(e, fallbackError: 'Push token registration failed');
    }
  }

  Future<Response> _handleDeletePushToken(
    Request request,
    String deviceId,
  ) async {
    try {
      final tenantId = _getTenantId(request);
      final userId = _getUserId(request);
      await _service.removeDeviceToken(
        tenantId: tenantId,
        userId: userId,
        deviceId: deviceId,
      );
      return _jsonResponse({'message': 'Push token removed'});
    } catch (e) {
      print('Error deleting push token: $e');
      return _errorResponse(e, fallbackError: 'Push token delete failed');
    }
  }

  String _getTenantId(Request request) {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final tenantId = userContext?['tenant_id']?.toString();
    if (tenantId == null || tenantId.isEmpty) {
      throw _NotificationRouteException(
        statusCode: 403,
        code: 'TENANT_ID_MISSING',
        message: 'Authenticated user is missing a canonical tenant_id link.',
      );
    }
    return tenantId;
  }

  String _getUserId(Request request) {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final userId =
        userContext?['uid']?.toString() ??
        userContext?['user_id']?.toString() ??
        userContext?['sub']?.toString();
    if (userId == null || userId.isEmpty) {
      throw _NotificationRouteException(
        statusCode: 401,
        code: 'USER_ID_MISSING',
        message: 'Authenticated user context is missing uid/user_id/sub.',
      );
    }
    return userId;
  }

  Response _errorResponse(Object error, {required String fallbackError}) {
    if (error is _NotificationRouteException) {
      return Response(
        error.statusCode,
        body: jsonEncode({'error': error.message, 'code': error.code}),
        headers: {'Content-Type': 'application/json'},
      );
    }

    if (_isNotificationSchemaError(error)) {
      return Response(
        503,
        body: jsonEncode({
          'error': 'Notification storage unavailable',
          'code': 'NOTIFICATION_SCHEMA_MISSING',
          'details':
              'Run backend/internal-tooling/sql/2026-03-27_application_data_create_notification_settings.sql in application_data and backend/internal-tooling/sql/2026-03-27_user_profiles_create_notification_tables.sql in user_profiles.',
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }

    if (error is DatabaseConnectionException) {
      return Response(
        500,
        body: jsonEncode({
          'error': fallbackError,
          'code': error.code ?? 'NOTIFICATION_DB_ERROR',
          'details': error.message,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }

    return Response.internalServerError(
      body: jsonEncode({'error': fallbackError}),
      headers: {'Content-Type': 'application/json'},
    );
  }

  bool _isNotificationSchemaError(Object error) {
    if (error is DatabaseConnectionException &&
        error.code == 'SCHEMA_MISSING_TABLES') {
      return true;
    }

    final message = error.toString().toLowerCase();
    final touchesNotificationSchema =
        message.contains('notification_settings') ||
        message.contains('notification_device_tokens') ||
        message.contains('user_notifications');

    final looksLikeSchemaFailure =
        message.contains('does not exist') ||
        message.contains('undefined table') ||
        message.contains('missing required tables');

    return touchesNotificationSchema && looksLikeSchemaFailure;
  }

  Response _jsonResponse(Map<String, dynamic> body) {
    return Response.ok(
      jsonEncode(body),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

class _NotificationRouteException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const _NotificationRouteException({
    required this.statusCode,
    required this.code,
    required this.message,
  });
}
