import 'dart:convert';
import 'package:dartcloudfunctions_core/services/alert_type_service.dart';
import 'package:dartcloudfunctions_infra/persistence/alert_type_repository_impl.dart';
import 'package:ds_shelf/ds_shelf.dart';

// Define a service for getting alert types
Future<Response> getAlertTypes(Request request) async {
  try {
    // Initialize the service

    final repository = AlertTypeRepositoryImpl();
    final service = AlertTypeService(
      repository,
    ); // Assuming you have a service with this method
    final alerts = await service.getAll();

    // Prepare the response
    final response = alerts
        .map((a) => {'id': a.id, 'type': a.type, 'description': a.description})
        .toList();

    // Return the response
    return Response.ok(
      jsonEncode(response),
      headers: {'Content-Type': 'application/json'},
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Failed to fetch alert types: $e'}),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
