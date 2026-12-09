import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class DartRuntimeController {
  final RuntimeVersionService _runtimeService;
  final _logger = LOGGING.Logger('DartRuntimeController');

  DartRuntimeController(this._runtimeService);

  Future<Response> getCatalog(Request request) async {
    try {
      final catalog = await _runtimeService.getCatalog();
      return Response.ok(
        jsonEncode(catalog.toJson()),
        headers: {'Content-Type': 'application/json'},
      );
    } on StateError catch (e, stackTrace) {
      _logger.severe('Runtime catalog misconfigured', e, stackTrace);
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'RUNTIME_CATALOG_MISCONFIGURED',
            message: e.message,
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      _logger.severe('Error fetching runtime catalog', e, stackTrace);
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'RUNTIME_FETCH_ERROR',
            message: 'Failed to fetch Dart runtime versions',
            meta: {'details': e.toString()},
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
