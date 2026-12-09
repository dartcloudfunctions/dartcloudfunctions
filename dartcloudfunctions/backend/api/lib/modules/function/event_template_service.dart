import 'package:dartcloudfunctions_core/entities/template.dart';
import 'package:dartcloudfunctions_infra/persistence/database_service.dart';
// Adjust path if needed

class EventService {
  Future<List<Template>> getEventTemplates() async {
    try {
      final result = await DatabaseService.getEventTemplates();

      // Build list of Template objects
      List<Template> templates =
          result.map((row) => Template.fromMap(row)).toList();

      return templates;
    } catch (e) {
      throw Exception('Error fetching event templates: $e');
    }
  }
}
