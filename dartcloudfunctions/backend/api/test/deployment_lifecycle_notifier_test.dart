import 'package:dartcloudfunctions_api/modules/deploy/deployment_lifecycle_notifier.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:test/test.dart';

void main() {
  group('DeploymentLifecycleNotifier', () {
    test('emits deployment succeeded notification to requester', () async {
      final notifications = _RecordingNotificationService();
      final notifier = DeploymentLifecycleNotifier(
        notifications,
        appBaseUrlProvider: () => 'https://app.dartcloudfunctions.com/',
      );

      await notifier.notifySucceeded(
        deployment: _deployment(),
        function: _function(),
        endpoint: 'https://fn.example.com',
        imageRef: 'us-docker.pkg.dev/project/repo/fn:latest',
      );

      expect(notifications.sent, hasLength(1));
      final notification = notifications.sent.single;
      expect(notification.tenantId, 'tenant-1');
      expect(notification.userId, 'user-1');
      expect(notification.type, NotifType.function);
      expect(notification.title, 'Deployment succeeded');
      expect(notification.message, 'Deployment succeeded for "ProcessLead".');
      expect(notification.data['notification_kind'], 'deployment_lifecycle');
      expect(notification.data['deployment_id'], 'dep-1');
      expect(notification.data['function_id'], 'fn-1');
      expect(notification.data['function_name'], 'ProcessLead');
      expect(notification.data['project_id'], 'project-1');
      expect(notification.data['provider'], 'gcp');
      expect(notification.data['status'], 'succeeded');
      expect(notification.data['endpoint'], 'https://fn.example.com');
      expect(
        notification.data['deep_link'],
        'https://app.dartcloudfunctions.com/enterprise?functionId=fn-1&deploymentId=dep-1',
      );
    });

    test('emits deployment failed notification with trimmed summary', () async {
      final notifications = _RecordingNotificationService();
      final notifier = DeploymentLifecycleNotifier(notifications);

      await notifier.notifyFailed(
        deployment: _deployment(),
        function: _function(),
        failureSummary:
            '  Cloud Build failed\nbecause logs were unavailable.  ',
        errorCode: 'DEPLOY_COMMAND_FAILED',
      );

      expect(notifications.sent, hasLength(1));
      final notification = notifications.sent.single;
      expect(notification.title, 'Deployment failed');
      expect(
        notification.message,
        'Deployment failed for "ProcessLead": Cloud Build failed because logs were unavailable.',
      );
      expect(notification.data['status'], 'failed');
      expect(notification.data['error_code'], 'DEPLOY_COMMAND_FAILED');
      expect(
        notification.data['failure_summary'],
        'Cloud Build failed because logs were unavailable.',
      );
      expect(
        notification.data['deep_link'],
        '/enterprise?functionId=fn-1&deploymentId=dep-1',
      );
    });

    test('skips notification when requester is missing', () async {
      final notifications = _RecordingNotificationService();
      final notifier = DeploymentLifecycleNotifier(notifications);

      await notifier.notifySucceeded(
        deployment: {..._deployment(), 'requested_by_uid': null},
        function: _function(),
      );

      expect(notifications.sent, isEmpty);
    });
  });
}

Map<String, dynamic> _deployment() => {
  'id': 'dep-1',
  'project_id': 'project-1',
  'function_id': 'fn-1',
  'provider': 'gcp',
  'hosting_model': 'cloud_run',
  'tenant_id': 'tenant-1',
  'requested_by_uid': 'user-1',
};

FunctionModel _function() {
  final now = DateTime.utc(2026, 4, 29);
  return FunctionModel(
    id: 'fn-1',
    projectId: 'project-1',
    tenantId: 'tenant-1',
    name: 'ProcessLead',
    description: '',
    lastChangeBy: 'user-1',
    accessManagement: 'public',
    codeFile: 'gs://bucket/main.dart',
    pubspecYamlFile: 'gs://bucket/pubspec.yaml',
    dockerFile: 'gs://bucket/Dockerfile',
    status: 'deploying',
    runtime: 'dart-3.8',
    createdAt: now,
    updatedAt: now,
  );
}

final class _RecordingNotificationService implements NotificationService {
  final List<_SentNotification> sent = [];

  @override
  Future<void> sendNotification({
    required String tenantId,
    required NotifType type,
    required String message,
    String? title,
    String? userId,
    Map<String, dynamic>? data,
  }) async {
    sent.add(
      _SentNotification(
        tenantId: tenantId,
        userId: userId,
        type: type,
        title: title,
        message: message,
        data: data ?? const <String, dynamic>{},
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SentNotification {
  final String tenantId;
  final String? userId;
  final NotifType type;
  final String? title;
  final String message;
  final Map<String, dynamic> data;

  const _SentNotification({
    required this.tenantId,
    required this.userId,
    required this.type,
    required this.title,
    required this.message,
    required this.data,
  });
}
