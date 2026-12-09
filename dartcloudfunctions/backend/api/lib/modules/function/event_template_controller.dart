import 'dart:convert';

import 'package:ds_shelf/ds_shelf.dart';

import 'event_template_service.dart'; // Adjust path if needed

Future<Response> getEventTemplates(Request request) async {
  try {
    final service = EventService();
    final templates = await service.getEventTemplates();

    return Response.ok(
      jsonEncode({'event_templates': templates}),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Error fetching event templates: $e'}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
