import 'package:dartcloudfunctions_core/entities/template.dart';
import 'package:dartcloudfunctions_infra/persistence/database_service.dart';

class FunctionService {
  Future<List<Template>> getFunctionTemplates() async {
    try {
      final result = await DatabaseService.getFunctionTemplates();

      // Use Template.fromMap to build the objects
      List<Template> templates =
          result.map((row) => Template.fromMap(row)).toList();

      return templates;
    } catch (e) {
      throw Exception('Error fetching function templates: $e');
    }
  }
}
