class Organization {
  final String id;
  final String name;
  final String ownerId;
  final String? description;
  final String? website;
  final String? logoUrl;
  final Map<String, dynamic> settings;
  final DateTime createdAt;
  final DateTime updatedAt;

  Organization({
    required this.id,
    required this.name,
    required this.ownerId,
    this.description,
    this.website,
    this.logoUrl,
    this.settings = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory Organization.fromJson(Map<String, dynamic> json) {
    return Organization(
      id: json['id'],
      name: json['name'],
      ownerId: json['owner_id'],
      description: json['description'],
      website: json['website'],
      logoUrl: json['logo_url'],
      settings: json['settings'] ?? {},
      // 🔹 FIX: Check if it's already a DateTime, otherwise parse the String
      createdAt: json['created_at'] is DateTime
          ? json['created_at']
          : DateTime.parse(json['created_at'].toString()),
      updatedAt: json['updated_at'] is DateTime
          ? json['updated_at']
          : DateTime.parse(json['updated_at'].toString()),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'owner_id': ownerId,
    'description': description,
    'website': website,
    'logo_url': logoUrl,
    'settings': settings,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
