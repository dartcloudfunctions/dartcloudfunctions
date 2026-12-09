import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/function/trigger_type_controller.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('TriggerTypeController', () {
    test('returns the static trigger catalog', () async {
      const controller = TriggerTypeController();

      final response = await controller.getAll(
        Request(
          'GET',
          Uri.parse('http://localhost/api/v1/functions/trigger-types'),
        ),
      );

      expect(response.statusCode, 200);

      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(body['status'], 'success');
      expect(body['message'], 'Trigger type catalog retrieved successfully');
      expect(body['data'], [
        {
          'id': 'public',
          'type': 'Public',
          'description': 'Function is accessible to the public internet',
        },
        {
          'id': 'private',
          'type': 'Private',
          'description': 'Function requires authentication',
        },
      ]);
    });
  });
}
