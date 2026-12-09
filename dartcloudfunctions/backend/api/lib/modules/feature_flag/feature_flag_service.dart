import 'package:dartcloudfunctions_api/config/feature_flag_config.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

/// Service wrapper for evaluating feature flags from IntelliToggle.
class FeatureFlagService {
  static final logger = LOGGING.Logger('FeatureFlagService');
  static const Set<String> _unlimitedPlanTypes = {
    'standard',
    'enhanced',
    'enterprise',
  };
  static const Set<String> _unlimitedLimitFlags = {
    'limits.global.max_projects',
    'limits.project.max_functions',
  };

  /// Build evaluation context with tenant/plan info
  static Map<String, Object?> _buildContext({
    required String tenantId,
    required String planType,
    Map<String, Object?>? additionalContext,
  }) {
    return {
      'tenantId': tenantId,
      'plan': planType,
      'targetingKey': tenantId,
      'kind': 'organization',
      ...?additionalContext,
    };
  }

  /// Get a boolean flag value
  static Future<bool> getBoolean(
    String flagKey, {
    required String tenantId,
    required String planType,
    Map<String, Object?>? contextAttributes,
    bool defaultValue = false,
  }) async {
    try {
      final client = FeatureFlagConfig.client;
      final context = _buildContext(
        tenantId: tenantId,
        planType: planType,
        additionalContext: contextAttributes,
      );

      final result = await client.getBooleanValue(
        flagKey,
        defaultValue,
        evaluationContext: context,
        targetingKey: tenantId,
      );

      logger.info(
        'Flag evaluated: $flagKey = $result (plan: $planType, tenant: $tenantId)',
      );
      return result;
    } catch (e) {
      logger.warning('FeatureFlagService.getBoolean($flagKey) failed: $e');
      return defaultValue;
    }
  }

  /// Get a numeric flag value (e.g. limits, quotas)
  static Future<int> getNumber(
    String flagKey, {
    required String tenantId,
    required String planType,
    Map<String, Object?>? contextAttributes,
    int defaultValue = 0,
  }) async {
    try {
      final client = FeatureFlagConfig.client;
      final context = _buildContext(
        tenantId: tenantId,
        planType: planType,
        additionalContext: contextAttributes,
      );

      final result = await client.getIntegerValue(
        flagKey,
        defaultValue,
        evaluationContext: context,
        targetingKey: tenantId,
      );
      final normalizedResult = normalizeNumericLimit(
        flagKey,
        result,
        planType: planType,
      );

      if (normalizedResult != result) {
        logger.info(
          'Overriding numeric limit $flagKey from $result to $normalizedResult '
          '(plan: $planType, tenant: $tenantId)',
        );
      }

      logger.info(
        'Flag evaluated: $flagKey = $normalizedResult (plan: $planType, tenant: $tenantId)',
      );
      return normalizedResult;
    } catch (e) {
      logger.warning('FeatureFlagService.getNumber($flagKey) failed: $e');
      return normalizeNumericLimit(flagKey, defaultValue, planType: planType);
    }
  }

  /// Get a string flag value
  static Future<String> getString(
    String flagKey, {
    required String tenantId,
    required String planType,
    Map<String, Object?>? contextAttributes,
    String defaultValue = '',
  }) async {
    try {
      final client = FeatureFlagConfig.client;
      final context = _buildContext(
        tenantId: tenantId,
        planType: planType,
        additionalContext: contextAttributes,
      );

      final result = await client.getStringValue(
        flagKey,
        defaultValue,
        evaluationContext: context,
        targetingKey: tenantId,
      );

      logger.info(
        'Flag evaluated: $flagKey = $result (plan: $planType, tenant: $tenantId)',
      );
      return result;
    } catch (e) {
      logger.warning('FeatureFlagService.getString($flagKey) failed: $e');
      return defaultValue;
    }
  }

  /// Check if a numeric limit is reached (-1 means unlimited)
  static bool isLimitReached(int currentCount, int maxLimit) {
    if (maxLimit == -1) return false;
    return currentCount >= maxLimit;
  }

  /// Paid plans currently ship with unlimited projects and functions,
  /// regardless of the remote feature-flag value for those limits.
  static int normalizeNumericLimit(
    String flagKey,
    int value, {
    required String planType,
  }) {
    final normalizedPlanType = planType.trim().toLowerCase();
    if (_unlimitedPlanTypes.contains(normalizedPlanType) &&
        _unlimitedLimitFlags.contains(flagKey)) {
      return -1;
    }
    return value;
  }

  /// Extract plan name from subscription object.
  ///
  /// Returns the canonical plan string: sandbox, standard, enhanced, enterprise,
  /// or 'none' when the tenant has not yet selected a plan.
  static String extractPlanFromSubscription(
    Map<String, dynamic>? subscription,
  ) {
    if (subscription == null || subscription.isEmpty) {
      return 'none';
    }

    final plan = subscription['plan']?.toString().toLowerCase() ?? 'none';

    switch (plan) {
      case 'sandbox':
      case 'standard':
      case 'enhanced':
      case 'enterprise':
        return plan;
      default:
        return 'none';
    }
  }
}
