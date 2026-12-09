import 'package:dartcloudfunctions_core/entities/trigger_type.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class TriggerTypeRepositoryImpl implements TriggerTypeRepository {
  static final List<TriggerType> _defaultTriggerTypes = [
    TriggerType(
      id: 'public',
      type: 'Public',
      description: 'Function is accessible to the public internet',
    ),
    TriggerType(
      id: 'private',
      type: 'Private',
      description: 'Function requires authentication',
    ),
  ];

  @override
  Future<List<TriggerType>> getAll() async =>
      List<TriggerType>.unmodifiable(_defaultTriggerTypes);
}
