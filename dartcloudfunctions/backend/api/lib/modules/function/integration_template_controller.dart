// integration_template_controller.dart
import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/function/integration_template_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

Future<Response> getIntegrationTemplates(Request request) async {
  try {
    final service = IntegrationService();
    final templates = await service.getIntegrationTemplates();

    return Response.ok(
      jsonEncode({'integration_templates': templates}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Error fetching integration templates: $e'}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}

final Router integrationTemplatesRouter = Router()
  ..get('/', getIntegrationTemplates);
