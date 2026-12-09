class SubscriptionCheck {
  final bool isValid;
  final int? used; // optional quota usage (null if not tracked)
  final int? limit; // optional quota limit  (null if not tracked)
  final double? percentUsed;
  final bool hasWarning;
  final String? warningMessage;

  const SubscriptionCheck({
    required this.isValid,
    this.used,
    this.limit,
    this.percentUsed,
    this.hasWarning = false,
    this.warningMessage,
  });

  Map<String, dynamic> toJson() => {
    'isValid': isValid,
    'used': used,
    'limit': limit,
    'percentUsed': percentUsed,
    'hasWarning': hasWarning,
    'warningMessage': warningMessage,
  };
}
