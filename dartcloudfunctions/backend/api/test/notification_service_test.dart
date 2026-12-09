import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:test/test.dart';

void main() {
  group('NotificationService', () {
    test(
      'persists an in-app notification for the initiator when enabled',
      () async {
        final repo = _FakeNotificationRepository(
          settings: NotificationSettings(
            notifyNewAction: false,
            notifyNewEnvironment: false,
            notifyNewUser: false,
            notifyFunction: true,
            enableDesktop: false,
            enableEmail: false,
          ),
        );
        final service = NotificationService(
          repo,
          projectId: 'dartcloudfunctions-test',
          serviceAccountEmail: 'test-service-account@example.com',
        );

        await service.sendNotification(
          tenantId: 'tenant-1',
          userId: 'user-1',
          type: NotifType.function,
          message: 'Deployment is healthy',
          data: {'function_id': 'fn_123'},
        );

        expect(repo.createdNotifications, hasLength(1));
        expect(repo.createdNotifications.single.userId, 'user-1');
        expect(repo.createdNotifications.single.title, 'Function update');
        expect(repo.createdNotifications.single.data['function_id'], 'fn_123');
      },
    );

    test(
      'suppresses notification persistence when settings disable that type',
      () async {
        final repo = _FakeNotificationRepository(
          settings: NotificationSettings(
            notifyNewAction: false,
            notifyNewEnvironment: false,
            notifyNewUser: false,
            notifyFunction: false,
            enableDesktop: false,
            enableEmail: false,
          ),
        );
        final service = NotificationService(
          repo,
          projectId: 'dartcloudfunctions-test',
          serviceAccountEmail: 'test-service-account@example.com',
        );

        await service.sendNotification(
          tenantId: 'tenant-1',
          userId: 'user-1',
          type: NotifType.function,
          message: 'Deployment is healthy',
        );

        expect(repo.createdNotifications, isEmpty);
      },
    );

    test(
      'persists sandbox expiry notifications even when other categories are disabled',
      () async {
        final repo = _FakeNotificationRepository(
          settings: NotificationSettings(
            notifyNewAction: false,
            notifyNewEnvironment: false,
            notifyNewUser: false,
            notifyFunction: false,
            enableDesktop: false,
            enableEmail: false,
          ),
        );
        final service = NotificationService(
          repo,
          projectId: 'dartcloudfunctions-test',
          serviceAccountEmail: 'test-service-account@example.com',
        );

        await service.sendNotification(
          tenantId: 'tenant-1',
          userId: 'user-1',
          type: NotifType.sandboxExpiry,
          title: 'Sandbox expires in 3 days',
          message: 'Upgrade before the purge date to retain your data.',
        );

        expect(repo.createdNotifications, hasLength(1));
        expect(repo.createdNotifications.single.type, 'sandboxExpiry');
      },
    );
  });
}

class _FakeNotificationRepository implements NotificationRepository {
  final NotificationSettings settings;
  final List<InAppNotification> createdNotifications = [];

  _FakeNotificationRepository({required this.settings});

  @override
  Future<void> createInAppNotification(InAppNotification notification) async {
    createdNotifications.add(notification);
  }

  @override
  Future<void> deactivateDeviceToken({
    required String tenantId,
    required String userId,
    required String deviceId,
  }) async {}

  @override
  Future<String?> getLatestDeploymentRequesterUid({
    required String tenantId,
    required String functionId,
  }) async {
    return null;
  }

  @override
  Future<NotificationSettings> getSettings(String tenantId) async {
    return settings;
  }

  @override
  Future<String?> getUserEmail(String userId) async {
    return null;
  }

  @override
  Future<InAppNotificationPage> listInAppNotifications({
    required String tenantId,
    required String userId,
    int limit = 20,
    bool unreadOnly = false,
  }) async {
    return InAppNotificationPage(items: createdNotifications, unreadCount: 0);
  }

  @override
  Future<List<NotificationDeviceToken>> listDeviceTokens({
    required String tenantId,
    required String userId,
  }) async {
    return [];
  }

  @override
  Future<void> markAllNotificationsRead({
    required String tenantId,
    required String userId,
  }) async {}

  @override
  Future<void> markNotificationRead({
    required String tenantId,
    required String userId,
    required String notificationId,
  }) async {}

  @override
  Future<void> updateSettings(
    String tenantId,
    NotificationSettings settings,
  ) async {}

  @override
  Future<void> upsertDeviceToken(NotificationDeviceToken token) async {}
}
