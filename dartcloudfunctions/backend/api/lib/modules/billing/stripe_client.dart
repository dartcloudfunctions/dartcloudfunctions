// import 'dart:convert';

// import 'package:ds_standard_features/ds_standard_features.dart' as http;

// /// Minimal Stripe HTTP client (no external module).
// class StripeClient {
//   final String secret;
//   StripeClient(this.secret);

//   Map<String, String> get _headers => {
//     'Authorization': 'Bearer $secret',
//     'Content-Type': 'application/x-www-form-urlencoded',
//   };

//   Future<Map<String, dynamic>> createCheckoutSession(
//     Map<String, String> form,
//   ) async {
//     final res = await http.post(
//       Uri.parse('https://api.stripe.com/v1/checkout/sessions'),
//       headers: _headers,
//       body: form,
//     );
//     final body = jsonDecode(res.body);
//     if (res.statusCode >= 300) {
//       throw Exception('Stripe error: ${res.statusCode} $body');
//     }
//     return (body as Map).cast<String, dynamic>();
//   }

//   Future<Map<String, dynamic>> createPortalSession(
//     String customerId,
//     String returnUrl,
//   ) async {
//     final res = await http.post(
//       Uri.parse('https://api.stripe.com/v1/billing_portal/sessions'),
//       headers: _headers,
//       body: {'customer': customerId, 'return_url': returnUrl},
//     );
//     final body = jsonDecode(res.body);
//     if (res.statusCode >= 300) {
//       throw Exception('Stripe error: ${res.statusCode} $body');
//     }
//     return (body as Map).cast<String, dynamic>();
//   }

//   Future<Map<String, dynamic>> createCustomer({
//     required String email,
//     String? name,
//     String? tenantId,
//   }) async {
//     final res = await http.post(
//       Uri.parse('https://api.stripe.com/v1/customers'),
//       headers: _headers,
//       body: {
//         'email': email,
//         if (name != null) 'name': name,
//         if (tenantId != null) 'metadata[tenant_id]': tenantId,
//       },
//     );
//     final body = jsonDecode(res.body);
//     if (res.statusCode >= 300) {
//       throw Exception('Stripe error: ${res.statusCode} $body');
//     }
//     return (body as Map).cast<String, dynamic>();
//   }
// }
