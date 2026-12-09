import 'dart:convert';

import 'package:dartcloudfunctions_core/entities/trigger_type.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';

class TriggerTypeController {
  static final List<TriggerType> _defaultTriggerTypes = [
    TriggerType(
      id: 'public',
      type: 'Public',
      description: 'Function is accessible to the public internet',
    ),
    TriggerType(
      id: 'private',
      type: 'Private',
      description: 'Function requires authentication',
    ),
  ];

  const TriggerTypeController();

  Future<Response> getAll(Request request) async {
    final data =
        _defaultTriggerTypes.map((triggerType) => triggerType.toMap()).toList();

    return Response.ok(
      jsonEncode(
        successResponse(
          data: data,
          message: 'Trigger type catalog retrieved successfully',
        ),
      ),
      headers: {'Content-Type': 'application/json'},
    );
  }
}
