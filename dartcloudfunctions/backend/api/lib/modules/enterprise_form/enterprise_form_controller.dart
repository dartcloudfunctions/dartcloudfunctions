import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_service_form.dart';
import 'package:dartcloudfunctions_core/entities/enterpise_form.dart';
import 'package:ds_shelf/ds_shelf.dart';

class EnterpriseController {
  final EnterpriseLeadService _service;

  EnterpriseController(this._service);

  Future<Response> createEnterpriseLead(Request req) async {
    try {
      final body = await req.readAsString();
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        return _badRequest('Request body must be a JSON object.');
      }

      final data = Map<String, dynamic>.from(decoded);
      final submission = EnterpriseLeadSubmission.fromApiPayload(data);
      final missingFields = submission.missingRequiredFields();

      if (missingFields.isNotEmpty) {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'error': 'Missing required fields.',
            'missing_fields': missingFields,
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final lead = await _service.createEnterpriseLead(submission);

      return Response.ok(
        jsonEncode({'success': true, 'lead': lead.toJson()}),
        headers: {'Content-Type': 'application/json'},
      );
    } on FormatException {
      return _badRequest('Request body must be valid JSON.');
    } catch (e, st) {
      print('Error creating enterprise lead: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({
          'success': false,
          'error': 'Failed to create enterprise lead',
          'details': e.toString(),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Response _badRequest(String message) {
    return Response.badRequest(
      body: jsonEncode({'success': false, 'error': message}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
