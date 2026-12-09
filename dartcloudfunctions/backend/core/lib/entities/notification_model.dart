class NotificationSettings {
  final bool notifyNewAction;
  final bool notifyNewEnvironment;
  final bool notifyNewUser;
  final bool notifyFunction;

  final bool enableDesktop;
  final bool enableEmail;

  NotificationSettings({
    required this.notifyNewAction,
    required this.notifyNewEnvironment,
    required this.notifyNewUser,
    required this.notifyFunction,
    required this.enableDesktop,
    required this.enableEmail,
  });

  // JSON -> Object (From Frontend API call)
  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    return NotificationSettings(
      notifyNewAction: json['notify_new_action'] ?? false,
      notifyNewEnvironment: json['notify_new_environment'] ?? false,
      notifyNewUser: json['notify_new_user'] ?? false,
      notifyFunction: json['notify_function'] ?? false,
      enableDesktop: json['enable_desktop'] ?? false,
      enableEmail: json['enable_email'] ?? false,
    );
  }

  // Object -> JSON (To Frontend)
  Map<String, dynamic> toJson() {
    return {
      'notify_new_action': notifyNewAction,
      'notify_new_environment': notifyNewEnvironment,
      'notify_new_user': notifyNewUser,
      'notify_function': notifyFunction,
      'enable_desktop': enableDesktop,
      'enable_email': enableEmail,
    };
  }

  // DB Row -> Object
  factory NotificationSettings.fromDbRow(Map<String, dynamic> row) {
    return NotificationSettings(
      notifyNewAction: row['notify_new_action'] ?? false,
      notifyNewEnvironment: row['notify_new_environment'] ?? false,
      notifyNewUser: row['notify_new_user'] ?? false,
      notifyFunction: row['notify_function'] ?? false,
      enableDesktop: row['enable_desktop_notifications'] ?? false,
      enableEmail: row['enable_email_notifications'] ?? false,
    );
  }
}

class NotificationDeviceToken {
  final String id;
  final String tenantId;
  final String userId;
  final String deviceId;
  final String token;
  final String platform;
  final String? deviceName;
  final String? deviceType;
  final String? endpoint;
  final String? userAgent;
  final bool isActive;
  final DateTime lastSeenAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  NotificationDeviceToken({
    required this.id,
    required this.tenantId,
    required this.userId,
    required this.deviceId,
    required this.token,
    required this.platform,
    this.deviceName,
    this.deviceType,
    this.endpoint,
    this.userAgent,
    required this.isActive,
    required this.lastSeenAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory NotificationDeviceToken.fromDbRow(Map<String, dynamic> row) {
    return NotificationDeviceToken(
      id: row['id'].toString(),
      tenantId: row['tenant_id'].toString(),
      userId: row['user_id'].toString(),
      deviceId: row['device_id'].toString(),
      token: row['push_token'].toString(),
      platform: row['platform']?.toString() ?? 'web',
      deviceName: row['device_name']?.toString(),
      deviceType: row['device_type']?.toString(),
      endpoint: row['endpoint']?.toString(),
      userAgent: row['user_agent']?.toString(),
      isActive: row['is_active'] == true,
      lastSeenAt: _coerceDateTime(row['last_seen_at']),
      createdAt: _coerceDateTime(row['created_at']),
      updatedAt: _coerceDateTime(row['updated_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tenant_id': tenantId,
      'user_id': userId,
      'device_id': deviceId,
      'token': token,
      'platform': platform,
      'device_name': deviceName,
      'device_type': deviceType,
      'endpoint': endpoint,
      'user_agent': userAgent,
      'is_active': isActive,
      'last_seen_at': lastSeenAt.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}

class InAppNotification {
  final String id;
  final String tenantId;
  final String userId;
  final String type;
  final String title;
  final String message;
  final Map<String, dynamic> data;
  final bool isRead;
  final DateTime? readAt;
  final DateTime createdAt;

  InAppNotification({
    required this.id,
    required this.tenantId,
    required this.userId,
    required this.type,
    required this.title,
    required this.message,
    required this.data,
    required this.isRead,
    required this.createdAt,
    this.readAt,
  });

  factory InAppNotification.fromDbRow(Map<String, dynamic> row) {
    final rawPayload = row['payload'];
    final payload = rawPayload is Map<String, dynamic>
        ? rawPayload
        : <String, dynamic>{};

    return InAppNotification(
      id: row['id'].toString(),
      tenantId: row['tenant_id'].toString(),
      userId: row['user_id'].toString(),
      type: row['notification_type']?.toString() ?? 'system',
      title: row['title']?.toString() ?? 'Notification',
      message: row['message']?.toString() ?? '',
      data: payload,
      isRead: row['is_read'] == true,
      readAt: row['read_at'] == null ? null : _coerceDateTime(row['read_at']),
      createdAt: _coerceDateTime(row['created_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tenant_id': tenantId,
      'user_id': userId,
      'type': type,
      'title': title,
      'message': message,
      'data': data,
      'is_read': isRead,
      'read_at': readAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
    };
  }
}

class InAppNotificationPage {
  final List<InAppNotification> items;
  final int unreadCount;

  InAppNotificationPage({required this.items, required this.unreadCount});

  Map<String, dynamic> toJson() {
    return {
      'items': items.map((item) => item.toJson()).toList(),
      'unread_count': unreadCount,
    };
  }
}

DateTime _coerceDateTime(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.parse(value);
  return DateTime.now();
}
