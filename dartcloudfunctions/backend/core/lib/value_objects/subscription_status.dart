/// Subscription status matching Stripe lifecycle states.
enum SubscriptionStatus {
  /// Active and paid subscription
  active,

  /// Subscription canceled and no longer active
  canceled,

  /// Subscription incomplete (e.g., payment failed during creation)
  incomplete,

  /// Payment is past due
  pastDue,

  /// Subscription is paused. Existing resources remain intact, but new
  /// function creation and deployment are blocked.
  paused,

  /// Subscription in trial period
  trialing,
}

extension SubscriptionStatusX on SubscriptionStatus {
  /// Converts a string (e.g., from API) into a [SubscriptionStatus].
  /// Supports both Stripe-style and user-friendly values.
  static SubscriptionStatus fromString(String value) {
    switch (value.toLowerCase().replaceAll('_', '')) {
      case 'active':
        return SubscriptionStatus.active;
      case 'canceled':
      case 'cancelled': // allow both spellings
        return SubscriptionStatus.canceled;
      case 'incomplete':
        return SubscriptionStatus.incomplete;
      case 'pastdue':
      case 'past_due':
        return SubscriptionStatus.pastDue;
      case 'paused':
      case 'pause':
        return SubscriptionStatus.paused;
      case 'trialing':
      case 'trial':
        return SubscriptionStatus.trialing;
      default:
        throw ArgumentError('Invalid subscription status: $value');
    }
  }

  /// Returns the enum value name as a string (e.g., `active`, `pastDue`).
  String get name => toString().split('.').last;
}
