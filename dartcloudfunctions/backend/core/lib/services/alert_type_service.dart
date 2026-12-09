// alert_type_service.dart
import 'package:dartcloudfunctions_core/entities/alert_type.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class AlertTypeService {
  final AlertTypeRepository repository;

  AlertTypeService(this.repository);

  Future<List<AlertType>> getAll() => repository.getAll();
}
