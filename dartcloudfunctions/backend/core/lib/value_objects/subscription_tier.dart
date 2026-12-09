enum SubscriptionTier { sandbox, standard, enhanced, enterprise }

extension SubscriptionTierX on SubscriptionTier {
  static SubscriptionTier fromString(String value) {
    switch (value.toLowerCase()) {
      case 'sandbox':
        return SubscriptionTier.sandbox;
      case 'standard':
        return SubscriptionTier.standard;
      case 'enhanced':
        return SubscriptionTier.enhanced;
      case 'enterprise':
        return SubscriptionTier.enterprise;
      default:
        throw ArgumentError('Invalid subscription tier: $value');
    }
  }

  String get name => toString().split('.').last;
}
