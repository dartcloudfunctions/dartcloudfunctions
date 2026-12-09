class ConnectedDevice {
  final String id;
  final String userId;
  final String clientDeviceId;
  final String deviceName;
  final String deviceType;
  final String location;
  final String ipAddress;
  final DateTime lastActive;
  final bool isCurrentSession;

  ConnectedDevice({
    required this.id,
    required this.userId,
    required this.clientDeviceId,
    required this.deviceName,
    required this.deviceType,
    required this.location,
    required this.ipAddress,
    required this.lastActive,
    required this.isCurrentSession,
  });

  factory ConnectedDevice.fromDbRow(Map<String, dynamic> row) {
    return ConnectedDevice(
      id: row['id'].toString(),
      userId: row['user_id'],
      clientDeviceId: row['client_device_id'],
      deviceName: row['device_name'],
      deviceType: row['device_type'] ?? 'unknown',
      location: row['location'] ?? 'Unknown',
      ipAddress: row['ip_address'] ?? '',
      lastActive: row['last_active'] ?? DateTime.now(),
      isCurrentSession: row['is_current_session'] ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'client_device_id': clientDeviceId,
      'device_name': deviceName,
      'device_type': deviceType,
      'location': location,
      'ip_address': ipAddress,
      'last_active': lastActive.toIso8601String(),
      'is_current_session': isCurrentSession,
    };
  }
}
