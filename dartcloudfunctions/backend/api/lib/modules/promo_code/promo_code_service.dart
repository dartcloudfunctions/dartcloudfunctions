import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/promo_code.dart';
import 'package:postgres/postgres.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

/// Service for managing promo codes and discounts
class PromoCodeService {
  final LOGGING.Logger _logger = LOGGING.Logger('PromoCodeService');
  final PostgresPool _pool;

  PromoCodeService(AppConfiguration _, this._pool);

  Future<Connection> _conn() async => _pool.getAppConnection();

  /// Validates a promo code and returns discount information
  /// Returns null if code is invalid or expired
  Future<PromoCodeDetails?> validatePromoCode(String code) async {
    try {
      final conn = await _conn();
      final rs = await conn.execute(
        Sql.named('''
          SELECT 
            id, code, stripe_coupon_id, discount_type, discount_value,
            max_uses, times_used, valid_from, valid_until, is_active,
            applicable_plans, minimum_purchase_amount
          FROM public.promo_codes
          WHERE code = @code 
            AND is_active = TRUE
            AND (valid_from IS NULL OR valid_from <= NOW())
            AND (valid_until IS NULL OR valid_until >= NOW())
          LIMIT 1
        '''),
        parameters: {'code': code.toUpperCase()},
      );

      if (rs.isEmpty) {
        _logger.info('Promo code not found or expired: $code');
        return null;
      }

      final row = rs.first.toColumnMap();
      final maxUses = row['max_uses'] as int?;
      final timesUsed = row['times_used'] as int? ?? 0;

      // Check usage limit
      if (maxUses != null && timesUsed >= maxUses) {
        _logger.info('Promo code usage limit reached: $code');
        return null;
      }

      return PromoCodeDetails.fromMap(row.cast<String, dynamic>());
    } catch (e, st) {
      _logger.severe('Error validating promo code: $e', e, st);
      return null;
    }
  }

  /// Checks if a promo code is applicable to a specific plan
  Future<bool> isApplicableToPlan(String code, String planId) async {
    final promoDetails = await validatePromoCode(code);
    if (promoDetails == null) return false;

    // If no plans specified, applicable to all
    if (promoDetails.applicablePlans == null ||
        promoDetails.applicablePlans!.isEmpty) {
      return true;
    }

    return promoDetails.applicablePlans!.contains(planId.toLowerCase());
  }

  /// Increments the usage count for a promo code
  Future<void> incrementUsageCount(String code) async {
    try {
      final conn = await _conn();
      await conn.execute(
        Sql.named('''
          UPDATE public.promo_codes
          SET times_used = times_used + 1,
              updated_at = NOW()
          WHERE code = @code
        '''),
        parameters: {'code': code.toUpperCase()},
      );
      _logger.info('Incremented usage count for promo code: $code');
    } catch (e, st) {
      _logger.severe('Error incrementing promo code usage: $e', e, st);
      rethrow;
    }
  }

  /// Records promo code usage in payment transaction
  Future<void> recordPromoCodeUsage({
    required String code,
    required String tenantId,
    required String transactionId,
  }) async {
    try {
      final conn = await _conn();
      await conn.execute(
        Sql.named('''
          INSERT INTO public.promo_code_usage (
            promo_code, tenant_id, transaction_id, used_at
          ) VALUES (@code, @tenant_id, @transaction_id, NOW())
        '''),
        parameters: {
          'code': code.toUpperCase(),
          'tenant_id': tenantId,
          'transaction_id': transactionId,
        },
      );
      _logger.info('Recorded promo code usage: $code for tenant: $tenantId');
    } catch (e, st) {
      _logger.warning('Error recording promo code usage: $e', e, st);
      // Don't rethrow - usage recording failure shouldn't block checkout
    }
  }

  /// Creates a new promo code (admin function)
  Future<PromoCodeDetails> createPromoCode({
    required String code,
    required String stripeCouponId,
    required String discountType, // 'percentage' or 'fixed_amount'
    required double discountValue,
    int? maxUses,
    DateTime? validFrom,
    DateTime? validUntil,
    List<String>? applicablePlans,
    double? minimumPurchaseAmount,
  }) async {
    try {
      final conn = await _conn();
      final rs = await conn.execute(
        Sql.named('''
          INSERT INTO public.promo_codes (
            code, stripe_coupon_id, discount_type, discount_value,
            max_uses, times_used, valid_from, valid_until, is_active,
            applicable_plans, minimum_purchase_amount
          ) VALUES (
            @code, @stripe_id, @type, @value,
            @max_uses, 0, @valid_from, @valid_until, TRUE,
            @plans::text[], @min_amount
          )
          RETURNING 
            id, code, stripe_coupon_id, discount_type, discount_value,
            max_uses, times_used, valid_from, valid_until, is_active,
            applicable_plans, minimum_purchase_amount
        '''),
        parameters: {
          'code': code.toUpperCase(),
          'stripe_id': stripeCouponId,
          'type': discountType,
          'value': discountValue,
          'max_uses': maxUses,
          'valid_from': validFrom,
          'valid_until': validUntil,
          'plans': applicablePlans,
          'min_amount': minimumPurchaseAmount,
        },
      );

      _logger.info('Created promo code: $code');
      return PromoCodeDetails.fromMap(
        rs.first.toColumnMap().cast<String, dynamic>(),
      );
    } catch (e, st) {
      _logger.severe('Error creating promo code: $e', e, st);
      rethrow;
    }
  }

  /// Deactivates a promo code
  Future<void> deactivatePromoCode(String code) async {
    try {
      final conn = await _conn();
      await conn.execute(
        Sql.named('''
          UPDATE public.promo_codes
          SET is_active = FALSE,
              updated_at = NOW()
          WHERE code = @code
        '''),
        parameters: {'code': code.toUpperCase()},
      );
      _logger.info('Deactivated promo code: $code');
    } catch (e, st) {
      _logger.severe('Error deactivating promo code: $e', e, st);
      rethrow;
    }
  }

  /// Gets all active promo codes (admin function)
  Future<List<PromoCodeDetails>> listActivePromoCodes() async {
    try {
      final conn = await _conn();
      final rs = await conn.execute(
        Sql.named('''
          SELECT 
            id, code, stripe_coupon_id, discount_type, discount_value,
            max_uses, times_used, valid_from, valid_until, is_active,
            applicable_plans, minimum_purchase_amount
          FROM public.promo_codes
          WHERE is_active = TRUE
          ORDER BY created_at DESC
        '''),
      );

      return rs
          .map(
            (r) => PromoCodeDetails.fromMap(
              r.toColumnMap().cast<String, dynamic>(),
            ),
          )
          .toList();
    } catch (e, st) {
      _logger.severe('Error listing promo codes: $e', e, st);
      rethrow;
    }
  }
}
