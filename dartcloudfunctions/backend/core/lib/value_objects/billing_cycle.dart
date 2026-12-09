/// Payment frequency for subscriptions.
enum BillingCycle {
  /// Monthly billing
  monthly,

  /// Annual billing
  annual,

  /// Custom billing arrangements
  custom,
  weekly,
}

extension BillingCycleX on BillingCycle {
  /// Converts a string into a [BillingCycle].
  /// Supports case-insensitive matching.
  static BillingCycle fromString(String value) {
    switch (value.toLowerCase()) {
      case 'weekly':
        return BillingCycle.weekly;
      case 'monthly':
        return BillingCycle.monthly;
      case 'annual':
        return BillingCycle.annual;
      case 'custom':
        return BillingCycle.custom;
      default:
        throw ArgumentError('Invalid billing cycle: $value');
    }
  }

  /// Returns the enum value name as a string (e.g., `monthly`, `annual`, `custom`).
  String get name => toString().split('.').last;
}
