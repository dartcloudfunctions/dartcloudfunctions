/// Details of a promo code
class PromoCodeDetails {
  final String id;
  final String code;
  final String stripeCouponId;
  final String discountType; // 'percentage' or 'fixed_amount'
  final double discountValue;
  final int? maxUses;
  final int timesUsed;
  final DateTime? validFrom;
  final DateTime? validUntil;
  final bool isActive;
  final List<String>? applicablePlans;
  final double? minimumPurchaseAmount;

  PromoCodeDetails({
    required this.id,
    required this.code,
    required this.stripeCouponId,
    required this.discountType,
    required this.discountValue,
    this.maxUses,
    required this.timesUsed,
    this.validFrom,
    this.validUntil,
    required this.isActive,
    this.applicablePlans,
    this.minimumPurchaseAmount,
  });

  factory PromoCodeDetails.fromMap(Map<String, dynamic> map) {
    return PromoCodeDetails(
      id: map['id'] as String,
      code: map['code'] as String,
      stripeCouponId: map['stripe_coupon_id'] as String,
      discountType: map['discount_type'] as String,
      discountValue: (map['discount_value'] as num).toDouble(),
      maxUses: map['max_uses'] as int?,
      timesUsed: map['times_used'] as int? ?? 0,
      validFrom: map['valid_from'] as DateTime?,
      validUntil: map['valid_until'] as DateTime?,
      isActive: map['is_active'] as bool,
      applicablePlans: (map['applicable_plans'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList(),
      minimumPurchaseAmount: (map['minimum_purchase_amount'] as num?)
          ?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'stripeCouponId': stripeCouponId,
    'discountType': discountType,
    'discountValue': discountValue,
    'maxUses': maxUses,
    'timesUsed': timesUsed,
    'validFrom': validFrom?.toIso8601String(),
    'validUntil': validUntil?.toIso8601String(),
    'isActive': isActive,
    'applicablePlans': applicablePlans,
    'minimumPurchaseAmount': minimumPurchaseAmount,
  };
}
