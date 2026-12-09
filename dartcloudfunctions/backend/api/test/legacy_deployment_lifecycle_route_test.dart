import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_api/modules/function/trigger_type_controller.dart';
import 'package:dartcloudfunctions_api/route/function_routes.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('legacy deployment lifecycle routes', () {
    test('public deployment callback webhooks return 410 Gone', () async {
      final routes = FunctionRoutes(
        _controller(),
        const TriggerTypeController(),
        _UnusedPostgresPool(),
        AppConfiguration.forTesting(),
      );

      for (final path in [
        '/webhooks/create-docker',
        '/webhooks/create-deployment',
        '/webhooks/function-logs',
      ]) {
        final response = await routes.router(
          Request('POST', Uri.parse('https://example.com$path')),
        );
        final payload =
            jsonDecode(await response.readAsString()) as Map<String, dynamic>;

        expect(response.statusCode, 410);
        expect(payload['error']['code'], 'LEGACY_DEPLOYMENT_LIFECYCLE_RETIRED');
        final error = payload['error'] as Map<String, dynamic>;
        final replacement = error['replacement'] as Map<String, dynamic>;
        expect(
          replacement['createDeployment'],
          '/api/v1/projects/{projectId}/deployments',
        );
      }
    });

    test(
      'controller returns replacement async deployment API details',
      () async {
        final response = await _controller().legacyDeploymentLifecycleRetired(
          Request('POST', Uri.parse('https://example.com/retired')),
        );
        final payload =
            jsonDecode(await response.readAsString()) as Map<String, dynamic>;

        expect(response.statusCode, 410);
        final error = payload['error'] as Map<String, dynamic>;
        expect(error['message'], contains('legacy'));
        final replacement = error['replacement'] as Map<String, dynamic>;
        expect(
          replacement['getEvents'],
          '/api/v1/projects/{projectId}/deployments/{deploymentId}/events',
        );
      },
    );
  });
}

FunctionController _controller() {
  return FunctionController(
    _UnusedFunctionService(),
    _UnusedFileUploadService(),
    _UnusedPostgresPool(),
    _UnusedNotificationService(),
  );
}

final class _UnusedFunctionService implements FunctionService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FunctionService call: ${invocation.memberName}',
    );
  }
}

final class _UnusedFileUploadService implements FileUploadService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FileUploadService call: ${invocation.memberName}',
    );
  }
}

final class _UnusedPostgresPool implements PostgresPool {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected PostgresPool call: ${invocation.memberName}',
    );
  }
}

final class _UnusedNotificationService implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected NotificationService call: ${invocation.memberName}',
    );
  }
}
