class Product {
  final String id;
  final String stripeProductId;
  final String name;
  final String? description;
  final String type;
  final bool active;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  Product({
    required this.id,
    required this.stripeProductId,
    required this.name,
    this.description,
    required this.type,
    required this.active,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    id: json['id'],
    stripeProductId: json['stripe_product_id'],
    name: json['name'],
    description: json['description'],
    type: json['type'],
    active: json['active'],
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_product_id': stripeProductId,
    'name': name,
    'description': description,
    'type': type,
    'active': active,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
