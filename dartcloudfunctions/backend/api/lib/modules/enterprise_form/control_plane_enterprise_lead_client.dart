import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_core/entities/enterpise_form.dart';

class ControlPlaneEnterpriseLeadClient {
  ControlPlaneEnterpriseLeadClient({
    required String apiBaseUrl,
    required String productLeadApiKey,
    HttpClient? httpClient,
  }) : _apiBaseUrl = _normalizeUrl(apiBaseUrl),
       _productLeadApiKey = productLeadApiKey.trim(),
       _httpClient = httpClient ?? HttpClient();

  final String _apiBaseUrl;
  final String _productLeadApiKey;
  final HttpClient _httpClient;

  bool get isConfigured =>
      _apiBaseUrl.isNotEmpty && _productLeadApiKey.isNotEmpty;

  Future<Map<String, dynamic>?> submitLead(
    EnterpriseLeadSubmission submission,
  ) async {
    if (!isConfigured) {
      return null;
    }

    final uri = Uri.parse('$_apiBaseUrl/v1/product-enterprise-leads');
    final request = await _httpClient.postUrl(uri);
    request.headers.contentType = ContentType.json;
    request.headers.set('x-aortem-control-plane-key', _productLeadApiKey);
    request.write(
      jsonEncode({
        'productKey': 'dartcloudfunctions',
        'requestedPlan': 'enterprise',
        'source': 'dartcloudfunctions_product_app',
        'firstName': submission.firstName,
        'lastName': submission.lastName,
        'email': submission.email,
        'phone': submission.phone,
        'organization': submission.organization,
        'companySize': submission.companySize,
        'industry': submission.industry,
        'useCase': submission.useCase,
        'timeline': submission.timeline,
        'message': submission.message,
      }),
    );

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Control plane Enterprise lead intake failed: '
        '${response.statusCode} $body',
      );
    }

    if (body.trim().isEmpty) {
      return const {};
    }

    final decoded = jsonDecode(body);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    throw StateError(
      'Control plane Enterprise lead intake returned non-object.',
    );
  }

  static String _normalizeUrl(String value) {
    return value.trim().replaceFirst(RegExp(r'/+$'), '');
  }
}
