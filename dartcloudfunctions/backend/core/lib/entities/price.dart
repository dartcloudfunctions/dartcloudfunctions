class Price {
  final String id;
  final String stripePriceId;
  final String productId;
  final int? unitAmount;
  final String currency;
  final String type;
  final String? recurringInterval;
  final int recurringIntervalCount;
  final bool active;
  final String? nickname;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  Price({
    required this.id,
    required this.stripePriceId,
    required this.productId,
    this.unitAmount,
    required this.currency,
    required this.type,
    this.recurringInterval,
    this.recurringIntervalCount = 1,
    required this.active,
    this.nickname,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory Price.fromJson(Map<String, dynamic> json) => Price(
    id: json['id'],
    stripePriceId: json['stripe_price_id'],
    productId: json['product_id'],
    unitAmount: json['unit_amount'],
    currency: json['currency'],
    type: json['type'],
    recurringInterval: json['recurring_interval'],
    recurringIntervalCount: json['recurring_interval_count'] ?? 1,
    active: json['active'],
    nickname: json['nickname'],
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_price_id': stripePriceId,
    'product_id': productId,
    'unit_amount': unitAmount,
    'currency': currency,
    'type': type,
    'recurring_interval': recurringInterval,
    'recurring_interval_count': recurringIntervalCount,
    'active': active,
    'nickname': nickname,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
