class Subscription {
  final String id;
  final String stripeSubscriptionId;
  final String customerId;
  final String status;
  final DateTime currentPeriodStart;
  final DateTime currentPeriodEnd;
  final DateTime? trialStart;
  final DateTime? trialEnd;
  final bool cancelAtPeriodEnd;
  final DateTime? canceledAt;
  final DateTime? endedAt;
  final String? latestInvoiceId;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime updatedAt;

  Subscription({
    required this.id,
    required this.stripeSubscriptionId,
    required this.customerId,
    required this.status,
    required this.currentPeriodStart,
    required this.currentPeriodEnd,
    this.trialStart,
    this.trialEnd,
    this.cancelAtPeriodEnd = false,
    this.canceledAt,
    this.endedAt,
    this.latestInvoiceId,
    this.metadata = const {},
    required this.createdAt,
    required this.updatedAt,
  });

  factory Subscription.fromJson(Map<String, dynamic> json) => Subscription(
    id: json['id'],
    stripeSubscriptionId: json['stripe_subscription_id'],
    customerId: json['customer_id'],
    status: json['status'],
    currentPeriodStart: DateTime.parse(json['current_period_start']),
    currentPeriodEnd: DateTime.parse(json['current_period_end']),
    trialStart: json['trial_start'] != null
        ? DateTime.parse(json['trial_start'])
        : null,
    trialEnd: json['trial_end'] != null
        ? DateTime.parse(json['trial_end'])
        : null,
    cancelAtPeriodEnd: json['cancel_at_period_end'] ?? false,
    canceledAt: json['canceled_at'] != null
        ? DateTime.parse(json['canceled_at'])
        : null,
    endedAt: json['ended_at'] != null ? DateTime.parse(json['ended_at']) : null,
    latestInvoiceId: json['latest_invoice_id'],
    metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    createdAt: DateTime.parse(json['created_at']),
    updatedAt: DateTime.parse(json['updated_at']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'stripe_subscription_id': stripeSubscriptionId,
    'customer_id': customerId,
    'status': status,
    'current_period_start': currentPeriodStart.toIso8601String(),
    'current_period_end': currentPeriodEnd.toIso8601String(),
    'trial_start': trialStart?.toIso8601String(),
    'trial_end': trialEnd?.toIso8601String(),
    'cancel_at_period_end': cancelAtPeriodEnd,
    'canceled_at': canceledAt?.toIso8601String(),
    'ended_at': endedAt?.toIso8601String(),
    'latest_invoice_id': latestInvoiceId,
    'metadata': metadata,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}
