// Redemption tracking
class PromoCodeRedemption {
  final String id;
  final String promoCodeId;
  final String code; // Denormalized for easy lookup
  final String tenantId;
  final String userId;
  final String? subscriptionId; // Stripe subscription ID
  final String? invoiceId; // Stripe invoice ID
  final double orderValue;
  final double discountAmount;
  final DateTime redeemedAt;
  final Map<String, dynamic>? metadata;

  const PromoCodeRedemption({
    required this.id,
    required this.promoCodeId,
    required this.code,
    required this.tenantId,
    required this.userId,
    this.subscriptionId,
    this.invoiceId,
    required this.orderValue,
    required this.discountAmount,
    required this.redeemedAt,
    this.metadata,
  });

  factory PromoCodeRedemption.fromJson(Map<String, dynamic> json) {
    return PromoCodeRedemption(
      id: json['id'] as String,
      promoCodeId: json['promo_code_id'] as String,
      code: json['code'] as String,
      tenantId: json['tenant_id'] as String,
      userId: json['user_id'] as String,
      subscriptionId: json['subscription_id'] as String?,
      invoiceId: json['invoice_id'] as String?,
      orderValue: (json['order_value'] as num).toDouble(),
      discountAmount: (json['discount_amount'] as num).toDouble(),
      redeemedAt: DateTime.parse(json['redeemed_at']),
      metadata: json['metadata'] as Map<String, dynamic>?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'promo_code_id': promoCodeId,
      'code': code,
      'tenant_id': tenantId,
      'user_id': userId,
      'subscription_id': subscriptionId,
      'invoice_id': invoiceId,
      'order_value': orderValue,
      'discount_amount': discountAmount,
      'redeemed_at': redeemedAt.toIso8601String(),
      'metadata': metadata,
    };
  }
}
