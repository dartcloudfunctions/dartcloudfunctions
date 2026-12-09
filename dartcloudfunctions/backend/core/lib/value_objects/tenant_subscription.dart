import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as META;

/// Subscription information for a tenant
@META.immutable
class TenantSubscription {
  /// Current subscription plan
  final SubscriptionTier plan;

  /// Current status of the subscription
  final SubscriptionStatus status;

  /// Payment frequency
  final BillingCycle billingCycle;

  /// When the subscription started
  final DateTime startDate;

  /// When the subscription ends/renews
  final DateTime? endDate;

  /// External subscription identifier (e.g., Stripe)
  final String? externalId;

  /// Trial end date, if applicable
  final DateTime? trialEndDate;

  /// When the external subscription was canceled, if applicable.
  final DateTime? canceledAt;

  const TenantSubscription({
    required this.plan,
    required this.status,
    required this.billingCycle,
    required this.startDate,
    this.endDate,
    this.externalId,
    this.trialEndDate,
    this.canceledAt,
  });

  /// Create from JSON
  factory TenantSubscription.fromJson(Map<String, dynamic> json) {
    final rawPlan = (json['plan'] ?? '').toString().trim();
    final rawStatus = (json['status'] ?? '').toString().trim();
    final rawBillingCycle = (json['billingCycle'] ?? '').toString().trim();
    final now = DateTime.now().toUtc();

    return TenantSubscription(
      plan: SubscriptionTierX.fromString(rawPlan),
      status: SubscriptionStatusX.fromString(rawStatus),
      billingCycle: BillingCycleX.fromString(rawBillingCycle),
      startDate: _parseDate(json['startDate']) ?? now,
      endDate: _parseDate(json['endDate']),
      externalId: json['externalId'],
      trialEndDate: _parseDate(json['trialEndDate']),
      canceledAt: _parseDate(json['canceledAt'] ?? json['canceled_at']),
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'plan': plan.toString().split('.').last,
      'status': status.toString().split('.').last,
      'billingCycle': billingCycle.toString().split('.').last,
      'startDate': startDate.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
      'externalId': externalId,
      'trialEndDate': trialEndDate?.toIso8601String(),
      'canceledAt': canceledAt?.toIso8601String(),
    };
  }

  /// Check if subscription is active
  bool get isActive =>
      status == SubscriptionStatus.active ||
      (status == SubscriptionStatus.trialing &&
          (trialEndDate == null || trialEndDate!.isAfter(DateTime.now())));

  /// Create a copy with updated fields
  TenantSubscription copyWith({
    SubscriptionTier? plan,
    SubscriptionStatus? status,
    BillingCycle? billingCycle,
    DateTime? startDate,
    DateTime? endDate,
    int? maxEnvironments,
    int? maxFlags,
    String? externalId,
    bool? includesAnalytics,
    bool? includesMultivariate,
    bool? includesExperiments,
    DateTime? trialEndDate,
    DateTime? canceledAt,
  }) {
    return TenantSubscription(
      plan: plan ?? this.plan,
      status: status ?? this.status,
      billingCycle: billingCycle ?? this.billingCycle,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      externalId: externalId ?? this.externalId,
      trialEndDate: trialEndDate ?? this.trialEndDate,
      canceledAt: canceledAt ?? this.canceledAt,
    );
  }
}

DateTime? _parseDate(dynamic value) {
  if (value == null) {
    return null;
  }

  if (value is DateTime) {
    return value;
  }

  final raw = value.toString().trim();
  if (raw.isEmpty || raw == 'null') {
    return null;
  }

  return DateTime.tryParse(raw);
}
