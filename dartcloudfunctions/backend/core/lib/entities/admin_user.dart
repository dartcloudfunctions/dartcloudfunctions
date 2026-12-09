/// Admin user entity for DartCloudFunctions Admin Panel
/// Supports roles: viewer, admin, super_user
/// Location: core/lib/entities/admin_user.dart
class AdminUser {
  final String userId; // Firebase UID
  final String email; // @aortem.io email
  final String displayName;
  final String? photoUrl;
  final String? phone;
  final String? language;
  final String role; // 'viewer', 'admin', or 'super_user'
  final bool isActive;
  final bool
  autoProvisioned; // true = SSO auto-created, false = explicitly invited
  final String? ssoProvider; // 'google', 'microsoft', etc.
  final DateTime? lastSignInAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const AdminUser({
    required this.userId,
    required this.email,
    required this.displayName,
    this.photoUrl,
    this.phone,
    this.language,
    required this.role,
    this.isActive = true,
    this.autoProvisioned = false,
    this.ssoProvider,
    this.lastSignInAt,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Valid admin roles
  static const List<String> validRoles = ['viewer', 'admin', 'super_user'];

  /// Roles that can be assigned via invitation
  static const List<String> invitableRoles = ['viewer', 'admin'];

  /// Role hierarchy (higher number = more privileges)
  static const Map<String, int> roleHierarchy = {
    'viewer': 1,
    'admin': 2,
    'super_user': 3,
  };

  /// Check if user is super user (highest privilege)
  bool get isSuperUser => role == 'super_user';

  /// Backward-compatible response field for UI consumers.
  bool get isSuperAdmin => isSuperUser;

  /// Check if user can manage other admins
  bool get canManageAdmins => isSuperUser;

  /// Check if user can invite new admins
  bool get canInviteAdmins => isSuperUser;

  /// Check if user can view all tenants
  bool get canViewAllTenants => true; // All admin roles can view

  /// Check if user can mutate dashboard state
  bool get canWriteAdminData => roleLevel >= roleHierarchy['admin']!;

  /// Check if user can modify tenant subscriptions
  bool get canModifySubscriptions => isSuperUser;

  /// Get role level
  int get roleLevel => roleHierarchy[role] ?? 0;

  /// Check if role is valid
  static bool isValidRole(String role) => validRoles.contains(role);

  /// Check if role is invitable
  static bool isInvitableRole(String role) => invitableRoles.contains(role);

  /// Compare role levels
  bool hasHigherPrivilegeThan(AdminUser other) {
    return roleLevel > other.roleLevel;
  }

  factory AdminUser.fromMap(Map<String, dynamic> map) {
    return AdminUser(
      userId: map['user_id'] as String,
      email: map['email'] as String,
      displayName: map['display_name'] as String,
      photoUrl: map['photo_url'] as String?,
      phone: map['phone'] as String?,
      language: map['language'] as String? ?? 'en',
      role: map['role'] as String,
      isActive: map['is_active'] as bool? ?? true,
      autoProvisioned: map['auto_provisioned'] as bool? ?? false,
      ssoProvider: map['sso_provider'] as String?,
      lastSignInAt: map['last_signin_at'] != null
          ? (map['last_signin_at'] is DateTime
                ? map['last_signin_at'] as DateTime
                : DateTime.parse(map['last_signin_at'] as String))
          : null,
      createdAt: map['created_at'] is DateTime
          ? map['created_at'] as DateTime
          : DateTime.parse(map['created_at'] as String),
      updatedAt: map['updated_at'] is DateTime
          ? map['updated_at'] as DateTime
          : DateTime.parse(map['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'userId': userId,
      'email': email,
      'displayName': displayName,
      'photoUrl': photoUrl,
      'phone': phone,
      'language': language,
      'role': role,
      'isActive': isActive,
      'autoProvisioned': autoProvisioned,
      'ssoProvider': ssoProvider,
      'lastSignInAt': lastSignInAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isSuperUser': isSuperUser,
      'isSuperAdmin': isSuperAdmin,
      'canManageAdmins': canManageAdmins,
      'canInviteAdmins': canInviteAdmins,
    };
  }

  AdminUser copyWith({
    String? userId,
    String? email,
    String? displayName,
    String? photoUrl,
    String? phone,
    String? language,
    String? role,
    bool? isActive,
    bool? autoProvisioned,
    String? ssoProvider,
    DateTime? lastSignInAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AdminUser(
      userId: userId ?? this.userId,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      photoUrl: photoUrl ?? this.photoUrl,
      phone: phone ?? this.phone,
      language: language ?? this.language,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      autoProvisioned: autoProvisioned ?? this.autoProvisioned,
      ssoProvider: ssoProvider ?? this.ssoProvider,
      lastSignInAt: lastSignInAt ?? this.lastSignInAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory AdminUser.fromJson(Map<String, dynamic> json) {
    return AdminUser(
      userId: json['userId'] as String,
      email: json['email'] as String,
      displayName: json['displayName'] as String,
      photoUrl: json['photoUrl'] as String?,
      phone: json['phone'] as String?,
      language: json['language'] as String? ?? 'en',
      role: json['role'] as String,
      isActive: json['isActive'] as bool? ?? true,
      autoProvisioned: json['autoProvisioned'] as bool? ?? false,
      ssoProvider: json['ssoProvider'] as String?,
      lastSignInAt: json['lastSignInAt'] != null
          ? DateTime.parse(json['lastSignInAt'] as String)
          : null,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
    );
  }

  /// Create from result row (for PostgreSQL queries)
  factory AdminUser.fromRow(dynamic row) {
    return AdminUser(
      userId: row[0] as String,
      email: row[1] as String,
      displayName: row[2] as String,
      photoUrl: row[3] as String?,
      role: row[4] as String,
      isActive: row[5] as bool? ?? true,
      autoProvisioned: row[6] as bool? ?? false,
      ssoProvider: row[7] as String?,
      lastSignInAt: row[8] != null ? _ensureDateTime(row[8]) : null,
      createdAt: _ensureDateTime(row[9]),
      updatedAt: _ensureDateTime(row[10]),
    );
  }

  /// Ensure DateTime from database value
  static DateTime _ensureDateTime(dynamic value) {
    if (value is DateTime) return value;
    if (value is String) return DateTime.parse(value);
    return DateTime.now().toUtc();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AdminUser && other.userId == userId;
  }

  @override
  int get hashCode => userId.hashCode;

  @override
  String toString() =>
      'AdminUser(userId: $userId, email: $email, role: $role, autoProvisioned: $autoProvisioned)';
}
