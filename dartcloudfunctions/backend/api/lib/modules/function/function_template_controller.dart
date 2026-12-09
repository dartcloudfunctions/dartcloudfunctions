import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/function/function_template_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

// Adjust path if needed

Future<Response> getFunctionTemplates(Request request) async {
  try {
    final service = FunctionService();
    final templates = await service.getFunctionTemplates();

    return Response.ok(
      jsonEncode({'function_templates': templates}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Error fetching function templates: $e'}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
