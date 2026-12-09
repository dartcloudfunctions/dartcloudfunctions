import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'product_tour_service.dart';

class ProductTourController {
  final ProductTourService _service;

  ProductTourController(this._service);

  // GET /users/<userId>/tour-status
  Future<Response> getStatus(Request request, String userId) async {
    try {
      final isCompleted = await _service.isTourCompleted(userId);

      return Response.ok(
        jsonEncode({'completed': isCompleted}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // PUT /users/<userId>/tour-status
  Future<Response> updateStatus(Request request, String userId) async {
    try {
      final body = await request.readAsString();
      final data = jsonDecode(body) as Map<String, dynamic>;

      // Default to true if they just call the endpoint
      final bool status = data['completed'] ?? true;

      await _service.setTourCompleted(userId, status);

      return Response.ok(
        jsonEncode({'success': true, 'completed': status}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // DELETE /users/<userId>/tour-status
  Future<Response> deleteStatus(Request request, String userId) async {
    try {
      await _service.resetTour(userId);

      return Response.ok(
        jsonEncode({'success': true}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }
}
