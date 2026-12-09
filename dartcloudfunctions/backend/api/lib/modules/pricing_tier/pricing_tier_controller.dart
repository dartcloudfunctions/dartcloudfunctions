import 'dart:convert';
import 'package:dartcloudfunctions_api/modules/pricing_tier/pricing_tier_service.dart';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';


class PricingController {
  final PricingService _svc;
  PricingController(this._svc);

  Future<Response> getPricingTiers(Request req) async {
    try {
      final tiers = await _svc.getTiers();
      return Response.ok(
        jsonEncode(successResponse(
          data: tiers.map((t) => t.toJson()).toList(),
          message: "Pricing tiers fetched",
        )),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print("❌ getPricingTiers error: $e\n$st");
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'SERVER_ERROR', message: 'Failed to fetch pricing'),
        ),
      );
    }
  }
}
