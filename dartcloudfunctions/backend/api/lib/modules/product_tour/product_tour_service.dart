import 'package:dartcloudfunctions_infra/persistence/product_tour_repository.dart';

class ProductTourService {
  final ProductTourRepository _repository;

  ProductTourService(this._repository);

  Future<bool> isTourCompleted(String userId) async {
    return await _repository.getTourStatus(userId);
  }

  Future<void> setTourCompleted(String userId, bool status) async {
    await _repository.setTourStatus(userId, status);
  }

  Future<void> resetTour(String userId) async {
    await _repository.deleteTourStatus(userId);
  }
}
