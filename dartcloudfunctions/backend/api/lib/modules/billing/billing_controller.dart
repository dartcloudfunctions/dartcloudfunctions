import 'dart:convert';
import 'package:dartcloudfunctions_core/value_objects/response_wrapper.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

import 'billing_service.dart';

class BillingController {
  final LOGGING.Logger _logger = LOGGING.Logger('BillingController');
  final BillingService _service;

  BillingController(this._service);

  Future<Response> createCheckout(Request request) async {
    try {
      final tenantId = request.context['tenantId'] as String?;
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(
              fields: {'tenantId': 'Tenant ID missing in request context'},
            ),
          ),
        );
      }

      final bodyStr = await request.readAsString();
      if (bodyStr.isEmpty) {
        return Response.badRequest(body: jsonEncode({'error': 'Empty body'}));
      }
      final data = jsonDecode(bodyStr) as Map<String, dynamic>;

      final type = data['type'] as String?;
      final successUrl = data['successUrl'] as String?;
      final cancelUrl = data['cancelUrl'] as String?;

      if (type == null || successUrl == null || cancelUrl == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(
              fields: {
                if (type == null) 'type': 'required',
                if (successUrl == null) 'successUrl': 'required',
                if (cancelUrl == null) 'cancelUrl': 'required',
              },
            ),
          ),
        );
      }

      final customerId = data['customerId'] as String?;
      final referralId = data['promotekit_referral'] as String?;

      String checkoutUrl = '';

      if (type == 'subscription') {
        final planId = data['planId'] as String?;
        if (planId == null) {
          return Response.badRequest(
            body: jsonEncode(
              validationErrorResponse(fields: {'planId': 'required'}),
            ),
          );
        }

        checkoutUrl = await _service.createSubscriptionCheckout(
          tenantId: tenantId,
          planId: planId,
          successUrl: successUrl,
          cancelUrl: cancelUrl,
          customerId: customerId,
          referralId: referralId,
        );
      } else if (type == 'payment') {
        final productId = data['productId'] as String?;
        final amount = data['amount'] as int?;
        if (productId == null || amount == null || amount <= 0) {
          return Response.badRequest(
            body: jsonEncode(
              validationErrorResponse(
                fields: {
                  if (productId == null) 'productId': 'required',
                  if (amount == null || amount <= 0)
                    'amount': 'must be > 0 (cents)',
                },
              ),
            ),
          );
        }

        checkoutUrl = await _service.createPaymentCheckout(
          tenantId: tenantId,
          productId: productId,
          amount: amount,
          successUrl: successUrl,
          cancelUrl: cancelUrl,
          customerId: customerId,
          referralId: referralId,
        );
      } else {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'type': 'invalid'}),
          ),
        );
      }

      // Handle Sandbox "Free" Plan (empty URL)
      if (checkoutUrl.isEmpty) {
        return Response.ok(
          jsonEncode(successResponse(data: {'freePlan': true})),
          headers: {'Content-Type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode(successResponse(data: {'checkoutUrl': checkoutUrl})),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(code: 'VALIDATION_ERROR', message: e.message),
        ),
      );
    } catch (e, st) {
      _logger.severe('createCheckout error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'CHECKOUT_ERROR', message: e.toString()),
        ),
      );
    }
  }

  Future<Response> createPortal(Request request) async {
    try {
      final tenantId = request.context['tenantId'] as String?;
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'tenantId': 'missing'}),
          ),
        );
      }

      final bodyStr = await request.readAsString();
      final body = bodyStr.isNotEmpty ? jsonDecode(bodyStr) : {};
      final returnUrl =
          body['returnUrl'] as String? ?? 'https://yourapp.com/dashboard';

      final url = await _service.createPortalSession(
        tenantId: tenantId,
        returnUrl: returnUrl,
      );

      return Response.ok(
        jsonEncode(successResponse(data: {'portalUrl': url})),
        headers: {'Content-Type': 'application/json'},
      );
    } on StateError catch (e) {
      return Response.forbidden(
        jsonEncode(errorResponse(code: 'PORTAL_FORBIDDEN', message: e.message)),
      );
    } catch (e, st) {
      _logger.severe('createPortal error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'PORTAL_ERROR', message: e.toString()),
        ),
      );
    }
  }

  Future<Response> handleWebhook(Request request) async {
    try {
      final payload = await request.readAsString();
      final sigHeader = request.headers['stripe-signature'];

      if (sigHeader == null) {
        _logger.warning('Webhook missing stripe-signature header');
        return Response.badRequest(body: 'Missing stripe-signature header');
      }

      // Process webhook
      await _service.handleWebhookEvent(payload, sigHeader);

      return Response.ok(jsonEncode({'received': true}));
    } on Exception catch (e) {
      final errorMsg = e.toString();

      // Check if it's a signature validation error
      if (errorMsg.contains('Invalid signature')) {
        _logger.severe('Webhook signature validation failed');
        return Response(
          401,
          body: jsonEncode({'error': 'Invalid signature'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      // Other webhook processing errors
      _logger.severe('Webhook processing error: $errorMsg');
      return Response.internalServerError(
        body: jsonEncode({'error': errorMsg}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      _logger.severe('Unexpected webhook error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Internal server error'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> getSubscription(Request request) async {
    try {
      final tenantId = request.context['tenantId'] as String?;
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'tenantId': 'missing'}),
          ),
        );
      }
      final details = await _service.getSubscriptionDetails(tenantId);
      return Response.ok(
        jsonEncode(successResponse(data: details)),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'SUBSCRIPTION_ERROR', message: e.toString()),
        ),
      );
    }
  }

  Future<Response> getDowngradePreview(Request request) async {
    try {
      final tenantId = request.context['tenantId'] as String?;
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'tenantId': 'missing'}),
          ),
        );
      }

      final targetPlan = request.url.queryParameters['targetPlan'];
      if (targetPlan == null || targetPlan.trim().isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'targetPlan': 'required'}),
          ),
        );
      }

      final preview = await _service.getDowngradePreview(
        tenantId: tenantId,
        targetPlan: targetPlan,
      );
      return Response.ok(
        jsonEncode(successResponse(data: preview)),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(code: 'INVALID_TARGET_PLAN', message: e.message),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      _logger.severe('getDowngradePreview error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(code: 'DOWNGRADE_PREVIEW_ERROR', message: e.toString()),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> enforceDowngrade(Request request) async {
    try {
      final tenantId = request.context['tenantId'] as String?;
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'tenantId': 'missing'}),
          ),
        );
      }

      final bodyStr = await request.readAsString();
      final body = bodyStr.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(bodyStr) as Map<String, dynamic>;
      final targetPlan =
          body['targetPlan']?.toString() ??
          request.url.queryParameters['targetPlan'];
      final confirmed = body['confirmed'] == true;

      if (targetPlan == null || targetPlan.trim().isEmpty) {
        return Response.badRequest(
          body: jsonEncode(
            validationErrorResponse(fields: {'targetPlan': 'required'}),
          ),
        );
      }

      if (!confirmed) {
        return Response(
          409,
          body: jsonEncode(
            errorResponse(
              code: 'DOWNGRADE_CONFIRMATION_REQUIRED',
              message: 'Set confirmed=true before downgrade cleanup runs.',
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _service.enforceConfirmedDowngrade(
        tenantId: tenantId,
        targetPlan: targetPlan,
      );

      if (result['success'] != true) {
        return Response(
          409,
          body: jsonEncode(
            errorResponse(
              code: result['error'] as String,
              message: result['message'] as String,
              meta: result['preview'],
            ),
          ),
          headers: {'Content-Type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode(successResponse(data: result)),
        headers: {'Content-Type': 'application/json'},
      );
    } on ArgumentError catch (e) {
      return Response.badRequest(
        body: jsonEncode(
          errorResponse(code: 'INVALID_TARGET_PLAN', message: e.message),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      _logger.severe('enforceDowngrade error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode(
          errorResponse(
            code: 'DOWNGRADE_ENFORCEMENT_ERROR',
            message: e.toString(),
          ),
        ),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
