import 'dart:convert';

import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';

class EnterpriseFormKeyController {
  final AppConfiguration _config;

  EnterpriseFormKeyController(this._config);

  /// Get public enterprise form configuration.
  Future<Response> getEnterpriseFormValue(Request req) async {
    try {
      return Response.ok(
        jsonEncode(
          successResponse(
            data: {
              'enterprise_recipient': _config.enterpriseSubmissionRecipient,
            },
            message: 'Enterprise form configuration retrieved successfully',
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('❌ getEnterpriseFormValue error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'ENTERPRISE_FORM_FETCH_FAILED',
            message: e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
