import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:firebase_fcm_client/firebase_fcm_client.dart';

enum NotifType { newAction, newEnvironment, newUser, function, sandboxExpiry }

class NotificationService {
  final NotificationRepository _repo;
  final BrevoEmailService? _emailService;
  final String _projectId;
  final String _serviceAccountEmail;

  NotificationService(
    this._repo, {
    required String projectId,
    required String serviceAccountEmail,
    BrevoEmailService? emailService,
  }) : _projectId = projectId,
       _serviceAccountEmail = serviceAccountEmail,
       _emailService = emailService;

  Future<FCMClient> _getClient() async {
    return FCMClient.fromServerCredentials(
      projectId: _projectId,
      targetServiceAccountEmail: _serviceAccountEmail,
    );
  }

  Future<void> sendNotification({
    required String tenantId,
    required NotifType type,
    required String message,
    String? title,
    String? userId,
    Map<String, dynamic>? data,
  }) async {
    try {
      final settings = await _repo.getSettings(tenantId);
      if (!_shouldSend(type, settings)) {
        print('Notification suppressed by settings ($type)');
        return;
      }

      final resolvedTitle = title ?? _defaultTitleForType(type);
      final payload = _stringifyData({
        'type': type.name,
        'tenant_id': tenantId,
        ...?data,
      });

      if (userId != null && userId.isNotEmpty) {
        await _repo.createInAppNotification(
          InAppNotification(
            id: generateSafeUniqueIdUUID(),
            tenantId: tenantId,
            userId: userId,
            type: type.name,
            title: resolvedTitle,
            message: message,
            data: data ?? const <String, dynamic>{},
            isRead: false,
            createdAt: DateTime.now(),
          ),
        );

        if (settings.enableEmail) {
          await _sendEmail(userId, resolvedTitle, message);
        }

        if (settings.enableDesktop) {
          await _sendPushToUser(
            tenantId: tenantId,
            userId: userId,
            title: resolvedTitle,
            message: message,
            data: payload,
          );
        }
        return;
      }

      if (settings.enableDesktop) {
        final fcm = await _getClient();
        await fcm.sendToTopic(
          'tenant_$tenantId',
          title: resolvedTitle,
          body: message,
          data: payload,
        );
      }
    } catch (e) {
      print('Failed to send notification: $e');
    }
  }

  Future<void> broadcastLog({
    required String tenantId,
    required String functionId,
    required String type,
    required String content,
    String severity = 'INFO',
  }) async {
    if (content.isEmpty) {
      return;
    }

    try {
      var safeContent = content;
      if (safeContent.length > 3000) {
        safeContent =
            '...[TRUNCATED]\n' +
            safeContent.substring(safeContent.length - 3000);
      }

      final fcm = await _getClient();
      final message = NotificationMessage(
        topic: 'tenant_$tenantId',
        notification: null,
        data: {
          'action': 'LOG_UPDATE',
          'functionId': functionId,
          'logType': type,
          'severity': severity,
          'content': safeContent,
          'timestamp': DateTime.now().toIso8601String(),
        },
        android: const AndroidConfig(priority: 'high'),
      );

      await fcm.send(message);
    } catch (e) {
      print('Failed to broadcast log: $e');
    }
  }

  Future<String?> getLatestDeploymentRequesterUid({
    required String tenantId,
    required String functionId,
  }) {
    return _repo.getLatestDeploymentRequesterUid(
      tenantId: tenantId,
      functionId: functionId,
    );
  }

  Future<InAppNotificationPage> listInbox({
    required String tenantId,
    required String userId,
    int limit = 20,
    bool unreadOnly = false,
  }) {
    return _repo.listInAppNotifications(
      tenantId: tenantId,
      userId: userId,
      limit: limit,
      unreadOnly: unreadOnly,
    );
  }

  Future<List<NotificationDeviceToken>> listDeviceTokens({
    required String tenantId,
    required String userId,
  }) {
    return _repo.listDeviceTokens(tenantId: tenantId, userId: userId);
  }

  Future<void> registerDeviceToken({
    required String tenantId,
    required String userId,
    required String deviceId,
    required String token,
    String platform = 'web',
    String? deviceName,
    String? deviceType,
    String? endpoint,
    String? userAgent,
  }) {
    return _repo.upsertDeviceToken(
      NotificationDeviceToken(
        id: generateSafeUniqueIdUUID(),
        tenantId: tenantId,
        userId: userId,
        deviceId: deviceId,
        token: token,
        platform: platform,
        deviceName: deviceName,
        deviceType: deviceType,
        endpoint: endpoint,
        userAgent: userAgent,
        isActive: true,
        lastSeenAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<void> removeDeviceToken({
    required String tenantId,
    required String userId,
    required String deviceId,
  }) {
    return _repo.deactivateDeviceToken(
      tenantId: tenantId,
      userId: userId,
      deviceId: deviceId,
    );
  }

  Future<void> markNotificationRead({
    required String tenantId,
    required String userId,
    required String notificationId,
  }) {
    return _repo.markNotificationRead(
      tenantId: tenantId,
      userId: userId,
      notificationId: notificationId,
    );
  }

  Future<void> markAllNotificationsRead({
    required String tenantId,
    required String userId,
  }) {
    return _repo.markAllNotificationsRead(tenantId: tenantId, userId: userId);
  }

  bool _shouldSend(NotifType type, NotificationSettings settings) {
    switch (type) {
      case NotifType.newAction:
        return settings.notifyNewAction;
      case NotifType.newEnvironment:
        return settings.notifyNewEnvironment;
      case NotifType.newUser:
        return settings.notifyNewUser;
      case NotifType.function:
        return settings.notifyFunction;
      case NotifType.sandboxExpiry:
        return true;
    }
  }

  Future<void> _sendPushToUser({
    required String tenantId,
    required String userId,
    required String title,
    required String message,
    required Map<String, String> data,
  }) async {
    final devices = await _repo.listDeviceTokens(
      tenantId: tenantId,
      userId: userId,
    );
    if (devices.isEmpty) {
      return;
    }

    final fcm = await _getClient();
    for (final device in devices) {
      try {
        await fcm.sendToToken(
          device.token,
          title: title,
          body: message,
          data: data,
          webpush: WebpushConfig(
            data: data,
            notification: WebpushNotification(
              title: title,
              body: message,
              icon: '/icons/notification.svg',
              badge: '/icons/notification.svg',
            ),
          ),
        );
      } catch (e) {
        print('Failed to send push to device ${device.deviceId}: $e');
      }
    }
  }

  Future<void> _sendEmail(String userId, String title, String message) async {
    if (_emailService == null) {
      print('Notification email skipped: BrevoEmailService not configured');
      return;
    }

    final recipientEmail = await _repo.getUserEmail(userId);
    if (recipientEmail == null || recipientEmail.isEmpty) {
      print('Notification email skipped: no email for user $userId');
      return;
    }

    await _emailService.sendProductNotificationEmail(
      recipientEmail: recipientEmail,
      title: title,
      message: message,
    );
  }

  String _defaultTitleForType(NotifType type) {
    switch (type) {
      case NotifType.newAction:
        return 'New action';
      case NotifType.newEnvironment:
        return 'Environment update';
      case NotifType.newUser:
        return 'User update';
      case NotifType.function:
        return 'Function update';
      case NotifType.sandboxExpiry:
        return 'Sandbox expiry warning';
    }
  }

  Map<String, String> _stringifyData(Map<String, dynamic> input) {
    return input.map((key, value) => MapEntry(key, value?.toString() ?? ''));
  }
}
