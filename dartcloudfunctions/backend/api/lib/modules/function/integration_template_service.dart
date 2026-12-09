import 'package:dartcloudfunctions_core/entities/template.dart';
import 'package:dartcloudfunctions_infra/persistence/database_service.dart';

class IntegrationService {
  Future<List<Template>> getIntegrationTemplates() async {
    try {
      final result = await DatabaseService.getIntegrationTemplates();

      return result.map((row) => Template.fromMap(row)).toList();
    } catch (e) {
      throw Exception('Error fetching integration templates: $e');
    }
  }
}
