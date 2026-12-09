class SubscriptionItem {
  final String id;
  final String stripeSubscriptionItemId;
  final String subscriptionId;
  final String priceId;
  final int quantity;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  SubscriptionItem({
    required this.id,
    required this.stripeSubscriptionItemId,
    required this.subscriptionId,
    required this.priceId,
    this.quantity = 1,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory SubscriptionItem.fromJson(Map<String, dynamic> json) =>
      SubscriptionItem(
        id: json['id'],
        stripeSubscriptionItemId: json['stripe_subscription_item_id'],
        subscriptionId: json['subscription_id'],
        priceId: json['price_id'],
        quantity: json['quantity'] ?? 1,
        metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
        createdAt: DateTime.parse(json['created_at']),
        updatedAt: DateTime.parse(json['updated_at']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_subscription_item_id': stripeSubscriptionItemId,
    'subscription_id': subscriptionId,
    'price_id': priceId,
    'quantity': quantity,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
