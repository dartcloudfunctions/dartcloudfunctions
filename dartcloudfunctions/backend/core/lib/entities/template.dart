class Template {
  final int id;
  final String name;
  final String description;
  final String code;
  final DateTime? createdAt;

  Template({
    required this.id,
    required this.name,
    required this.description,
    required this.code,
    this.createdAt,
  });

  factory Template.fromMap(Map<String, dynamic> map) {
    return Template(
      id: map['id'] ?? 0,
      name: map['name'] ?? '',
      description: map['description'] ?? '',
      code: map['code'] ?? '',
      createdAt:
          map['created_at'] != null
              ? DateTime.tryParse(map['created_at'].toString())
              : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'code': code,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
    };
  }
}
