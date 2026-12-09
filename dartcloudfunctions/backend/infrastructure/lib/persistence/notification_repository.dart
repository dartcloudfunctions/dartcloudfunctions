import 'dart:convert';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class PostgresNotificationRepository implements NotificationRepository {
  final PostgresPool _dbPool;

  PostgresNotificationRepository(this._dbPool);

  @override
  Future<NotificationSettings> getSettings(String tenantId) async {
    try {
      final result = await _dbPool.queryApp(
        'SELECT * FROM notification_settings WHERE tenant_id = @tid',
        substitutionValues: {'tid': tenantId},
      );

      if (result.isEmpty) {
        // Default settings if none exist
        return NotificationSettings(
          notifyNewAction: false,
          notifyNewEnvironment: false,
          notifyNewUser: false,
          notifyFunction: false,
          enableDesktop: false,
          enableEmail: true,
        );
      }
      return NotificationSettings.fromDbRow(result.first);
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to load notification settings',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> updateSettings(
    String tenantId,
    NotificationSettings settings,
  ) async {
    try {
      // Upsert: Insert if new, Update if exists
      await _dbPool.queryApp(
        '''
        INSERT INTO notification_settings (
            tenant_id, notify_new_action, notify_new_environment, notify_new_user, 
            notify_function, enable_desktop_notifications, enable_email_notifications, updated_at
        )
        VALUES (@tid, @n_action, @n_env, @n_user, @n_func, @e_desk, @e_email, NOW())
        ON CONFLICT (tenant_id) 
        DO UPDATE SET 
            notify_new_action = EXCLUDED.notify_new_action,
            notify_new_environment = EXCLUDED.notify_new_environment,
            notify_new_user = EXCLUDED.notify_new_user,
            notify_function = EXCLUDED.notify_function,
            enable_desktop_notifications = EXCLUDED.enable_desktop_notifications,
            enable_email_notifications = EXCLUDED.enable_email_notifications,
            updated_at = NOW();
        ''',
        substitutionValues: {
          'tid': tenantId,
          'n_action': settings.notifyNewAction,
          'n_env': settings.notifyNewEnvironment,
          'n_user': settings.notifyNewUser,
          'n_func': settings.notifyFunction,
          'e_desk': settings.enableDesktop,
          'e_email': settings.enableEmail,
        },
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to save notification settings',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> upsertDeviceToken(NotificationDeviceToken token) async {
    try {
      await _dbPool.queryUser(
        '''
        WITH cleared_existing AS (
            DELETE FROM notification_device_tokens
            WHERE push_token = @push_token
               OR (user_id = @user_id AND device_id = @device_id)
        )
        INSERT INTO notification_device_tokens (
            id,
            tenant_id,
            user_id,
            device_id,
            push_token,
            platform,
            device_name,
            device_type,
            endpoint,
            user_agent,
            is_active,
            last_seen_at,
            created_at,
            updated_at
        )
        VALUES (
            @id,
            @tenant_id,
            @user_id,
            @device_id,
            @push_token,
            @platform,
            @device_name,
            @device_type,
            @endpoint,
            @user_agent,
            TRUE,
            NOW(),
            NOW(),
            NOW()
        );
        ''',
        substitutionValues: {
          'id': token.id,
          'tenant_id': token.tenantId,
          'user_id': token.userId,
          'device_id': token.deviceId,
          'push_token': token.token,
          'platform': token.platform,
          'device_name': token.deviceName,
          'device_type': token.deviceType,
          'endpoint': token.endpoint,
          'user_agent': token.userAgent,
        },
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to save notification device token',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<List<NotificationDeviceToken>> listDeviceTokens({
    required String tenantId,
    required String userId,
  }) async {
    try {
      final rows = await _dbPool.queryUser(
        '''
        SELECT *
        FROM notification_device_tokens
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          AND is_active = TRUE
        ORDER BY updated_at DESC
        ''',
        substitutionValues: {'tenant_id': tenantId, 'user_id': userId},
      );
      return rows.map(NotificationDeviceToken.fromDbRow).toList();
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to load notification device tokens',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> deactivateDeviceToken({
    required String tenantId,
    required String userId,
    required String deviceId,
  }) async {
    try {
      await _dbPool.queryUser(
        '''
        UPDATE notification_device_tokens
        SET is_active = FALSE,
            updated_at = NOW()
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          AND device_id = @device_id
        ''',
        substitutionValues: {
          'tenant_id': tenantId,
          'user_id': userId,
          'device_id': deviceId,
        },
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to remove notification device token',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<String?> getUserEmail(String userId) async {
    try {
      final rows = await _dbPool.queryUser(
        '''
        SELECT email
        FROM users
        WHERE uid = @user_id
        LIMIT 1
        ''',
        substitutionValues: {'user_id': userId},
      );
      if (rows.isEmpty) {
        return null;
      }
      return rows.first['email']?.toString();
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to load notification recipient email',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> createInAppNotification(InAppNotification notification) async {
    try {
      await _dbPool.queryUser(
        '''
        INSERT INTO user_notifications (
            id,
            tenant_id,
            user_id,
            notification_type,
            title,
            message,
            payload,
            is_read,
            read_at,
            created_at
        )
        VALUES (
            @id,
            @tenant_id,
            @user_id,
            @notification_type,
            @title,
            @message,
            CAST(@payload AS jsonb),
            @is_read,
            @read_at,
            NOW()
        )
        ''',
        substitutionValues: {
          'id': notification.id,
          'tenant_id': notification.tenantId,
          'user_id': notification.userId,
          'notification_type': notification.type,
          'title': notification.title,
          'message': notification.message,
          'payload': jsonEncode(notification.data),
          'is_read': notification.isRead,
          'read_at': notification.readAt?.toIso8601String(),
        },
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to save in-app notification',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<InAppNotificationPage> listInAppNotifications({
    required String tenantId,
    required String userId,
    int limit = 20,
    bool unreadOnly = false,
  }) async {
    try {
      final rows = await _dbPool.queryUser(
        '''
        SELECT *
        FROM user_notifications
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          ${unreadOnly ? 'AND is_read = FALSE' : ''}
        ORDER BY created_at DESC
        LIMIT @limit
        ''',
        substitutionValues: {
          'tenant_id': tenantId,
          'user_id': userId,
          'limit': limit,
        },
      );

      final unreadRows = await _dbPool.queryUser(
        '''
        SELECT COUNT(*) AS unread_count
        FROM user_notifications
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          AND is_read = FALSE
        ''',
        substitutionValues: {'tenant_id': tenantId, 'user_id': userId},
      );

      final items = rows
          .map((row) => InAppNotification.fromDbRow(_normalizeNotificationRow(row)))
          .toList();
      final unreadCount =
          int.tryParse(unreadRows.first['unread_count']?.toString() ?? '0') ?? 0;

      return InAppNotificationPage(items: items, unreadCount: unreadCount);
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to load in-app notifications',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> markNotificationRead({
    required String tenantId,
    required String userId,
    required String notificationId,
  }) async {
    try {
      await _dbPool.queryUser(
        '''
        UPDATE user_notifications
        SET is_read = TRUE,
            read_at = NOW()
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          AND id = @notification_id
        ''',
        substitutionValues: {
          'tenant_id': tenantId,
          'user_id': userId,
          'notification_id': notificationId,
        },
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to update notification read state',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<void> markAllNotificationsRead({
    required String tenantId,
    required String userId,
  }) async {
    try {
      await _dbPool.queryUser(
        '''
        UPDATE user_notifications
        SET is_read = TRUE,
            read_at = NOW()
        WHERE tenant_id = @tenant_id
          AND user_id = @user_id
          AND is_read = FALSE
        ''',
        substitutionValues: {'tenant_id': tenantId, 'user_id': userId},
      );
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to update notification read states',
        e,
        stackTrace,
      );
    }
  }

  @override
  Future<String?> getLatestDeploymentRequesterUid({
    required String tenantId,
    required String functionId,
  }) async {
    try {
      final rows = await _dbPool.queryApp(
        '''
        SELECT requested_by_uid
        FROM deployments
        WHERE tenant_id = @tenant_id
          AND function_id = @function_id
          AND requested_by_uid IS NOT NULL
        ORDER BY created_at DESC
        LIMIT 1
        ''',
        substitutionValues: {'tenant_id': tenantId, 'function_id': functionId},
      );
      if (rows.isEmpty) {
        return null;
      }
      return rows.first['requested_by_uid']?.toString();
    } catch (e, stackTrace) {
      _rethrowDatabaseError(
        'Failed to resolve latest deployment requester',
        e,
        stackTrace,
      );
    }
  }

  Never _rethrowDatabaseError(
    String message,
    Object error,
    StackTrace stackTrace,
  ) {
    print('$message: $error');

    if (error is DatabaseConnectionException) {
      Error.throwWithStackTrace(error, stackTrace);
    }

    Error.throwWithStackTrace(
      DatabaseConnectionException(
        message,
        code: 'QUERY_FAILED',
        cause: error,
      ),
      stackTrace,
    );
  }

  Map<String, dynamic> _normalizeNotificationRow(Map<String, dynamic> row) {
    final normalized = Map<String, dynamic>.from(row);
    final payload = normalized['payload'];
    if (payload is String && payload.isNotEmpty) {
      try {
        normalized['payload'] = jsonDecode(payload);
      } catch (_) {
        normalized['payload'] = <String, dynamic>{};
      }
    }
    return normalized;
  }
}
