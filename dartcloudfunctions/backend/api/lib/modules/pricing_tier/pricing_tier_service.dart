import 'package:dartcloudfunctions_core/entities/pricing_tier.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class PricingService {
  final PricingTireRepository repo;
  PricingService(this.repo);

  Future<List<PricingTierModel>> getTiers() {
    return repo.getAllTiers();
  }
}
