// lib/core/entities/user.dart

class UserModel {
  final int id;

  ///id
  final String uid;
  final String? email;
  final String displayName;
  final String role;
  final String userType;
  final bool isActive;

  final String? photoUrl;
  final String? timezone;
  final String? language;
  final Map<String, dynamic>? preferences;
  final Map<String, dynamic>? metadata;
  final DateTime? lastSignInAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? tenantId;
  final String? organizationId;
  final String? parentUserId;
  final String? phone;

  UserModel({
    required this.id,
    required this.uid,
    this.email,
    required this.displayName,
    required this.role,
    required this.userType,
    required this.isActive,
    this.photoUrl,
    this.timezone,
    this.language,
    this.preferences,
    this.metadata,
    this.lastSignInAt,
    required this.createdAt,
    required this.updatedAt,
    this.tenantId,
    this.organizationId,
    this.parentUserId,
    this.phone,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    // Helper to safely parse dates
    DateTime parseDate(dynamic value) {
      if (value is DateTime) return value;
      return DateTime.tryParse(value?.toString() ?? '') ?? DateTime.now();
    }

    return UserModel(
      // ID parsing (handles String or Int from DB)
      id: json['id'] is int
          ? json['id']
          : int.tryParse(json['id']?.toString() ?? '0') ?? 0,

      // Required Strings - using null-coalescing to prevent 'Null' is not a subtype of 'String'
      uid: json['uid']?.toString() ?? '',
      displayName: json['display_name']?.toString() ?? 'Unknown User',
      role: json['role']?.toString() ?? 'user',
      userType: json['user_type']?.toString() ?? 'individual',

      // Booleans
      isActive:
          json['is_active'] == true ||
          json['is_active'] == 1 ||
          json['is_active']?.toString() == 'true',

      // Nullable Strings
      email: json['email']?.toString(),
      photoUrl: json['photo_url']?.toString(),
      timezone: json['timezone']?.toString(),
      language: json['language']?.toString(),
      tenantId: json['tenant_id']?.toString(),
      organizationId: json['organization_id']?.toString(),
      parentUserId: json['parent_user_id']?.toString(),
      phone: json['phone']?.toString(),

      // Maps/JSONB
      preferences: json['preferences'] is Map
          ? Map<String, dynamic>.from(json['preferences'] as Map)
          : {},
      metadata: json['metadata'] is Map
          ? Map<String, dynamic>.from(json['metadata'] as Map)
          : {},

      // Dates
      lastSignInAt: json['last_sign_in_at'] != null
          ? DateTime.tryParse(json['last_sign_in_at'].toString())
          : null,
      createdAt: parseDate(json['created_at']),
      updatedAt: parseDate(json['updated_at']),
    );
  }

  UserModel copyWith({String? role}) {
    return UserModel(
      id: id,
      uid: uid,
      email: email,
      displayName: displayName,
      role: role ?? this.role,
      userType: userType,
      isActive: isActive,
      photoUrl: photoUrl,
      timezone: timezone,
      language: language,
      preferences: preferences,
      metadata: metadata,
      lastSignInAt: lastSignInAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
      tenantId: tenantId,
      organizationId: organizationId,
      parentUserId: parentUserId,
      phone: phone,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'uid': uid,
      'email': email,
      'display_name': displayName,
      'role': role,
      'user_type': userType,
      'is_active': isActive,
      'photo_url': photoUrl,
      'timezone': timezone,
      'language': language,
      'preferences': preferences,
      'metadata': metadata,
      'last_sign_in_at': lastSignInAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'tenant_id': tenantId,
      'organization_id': organizationId,
      'parent_user_id': parentUserId,
      'phone': phone,
    };
  }
}
