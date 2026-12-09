class StripeCustomer {
  final String id;
  final String userId;
  final String stripeCustomerId;
  final String email;
  final String? name;
  final String? phone;
  final Map<String, dynamic>? address;
  final List<dynamic>? taxIds;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  StripeCustomer({
    required this.id,
    required this.userId,
    required this.stripeCustomerId,
    required this.email,
    this.name,
    this.phone,
    this.address,
    this.taxIds,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory StripeCustomer.fromJson(Map<String, dynamic> json) => StripeCustomer(
    id: json['id'],
    userId: json['user_id'],
    stripeCustomerId: json['stripe_customer_id'],
    email: json['email'],
    name: json['name'],
    phone: json['phone'],
    address: json['address'],
    taxIds: json['tax_ids'],
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'stripe_customer_id': stripeCustomerId,
    'email': email,
    'name': name,
    'phone': phone,
    'address': address,
    'tax_ids': taxIds,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
