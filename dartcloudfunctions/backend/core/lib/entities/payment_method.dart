class PaymentMethod {
  final String id;
  final String stripePaymentMethodId;
  final String customerId;
  final String type;
  final String? cardBrand;
  final String? cardLast4;
  final int? cardExpMonth;
  final int? cardExpYear;
  final bool isDefault;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  PaymentMethod({
    required this.id,
    required this.stripePaymentMethodId,
    required this.customerId,
    required this.type,
    this.cardBrand,
    this.cardLast4,
    this.cardExpMonth,
    this.cardExpYear,
    this.isDefault = false,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory PaymentMethod.fromJson(Map<String, dynamic> json) => PaymentMethod(
    id: json['id'],
    stripePaymentMethodId: json['stripe_payment_method_id'],
    customerId: json['customer_id'],
    type: json['type'],
    cardBrand: json['card_brand'],
    cardLast4: json['card_last4'],
    cardExpMonth: json['card_exp_month'],
    cardExpYear: json['card_exp_year'],
    isDefault: json['is_default'] ?? false,
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_payment_method_id': stripePaymentMethodId,
    'customer_id': customerId,
    'type': type,
    'card_brand': cardBrand,
    'card_last4': cardLast4,
    'card_exp_month': cardExpMonth,
    'card_exp_year': cardExpYear,
    'is_default': isDefault,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
