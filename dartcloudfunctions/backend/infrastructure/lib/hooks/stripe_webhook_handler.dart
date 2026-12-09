// import 'dart:convert';
// import 'package:crypto/crypto.dart';

// /// Handler for verifying and parsing Stripe webhooks
// class WebhookHandler {
//   final String webhookSecret;

//   const WebhookHandler(this.webhookSecret);

//   /// Constructs a webhook event from the payload after verifying the signature.
//   Map<String, dynamic> constructEvent(
//     String payload,
//     String signatureHeader, {
//     int tolerance = 300, // 5 minutes tolerance
//   }) {
//     // 1. Verify Signature
//     if (!_verifySignature(payload, signatureHeader, tolerance: tolerance)) {
//       throw Exception('Invalid Stripe signature verification failed.');
//     }

//     // 2. Decode Payload
//     try {
//       return json.decode(payload) as Map<String, dynamic>;
//     } catch (e) {
//       throw Exception('Invalid JSON payload');
//     }
//   }

//   bool _verifySignature(
//     String payload,
//     String signatureHeader, {
//     int tolerance = 300,
//   }) {
//     try {
//       // Allow manual bypass if the secret itself is sent (for debugging only)
//       if (signatureHeader.trim() == webhookSecret) return true;

//       // Parse t=timestamp,v1=signature
//       final parts = signatureHeader.split(',');
//       var timestampStr = '';
//       var signatures = <String>[];

//       for (final part in parts) {
//         if (part.startsWith('t=')) {
//           timestampStr = part.substring(2);
//         } else if (part.startsWith('v1=')) {
//           signatures.add(part.substring(3));
//         }
//       }

//       if (timestampStr.isEmpty || signatures.isEmpty) return false;

//       // Check Timestamp (Prevent Replay Attacks)
//       final timestamp = int.parse(timestampStr);
//       final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
//       if ((now - timestamp).abs() > tolerance) return false;

//       // Compute Expected Signature
//       final signedPayload = '$timestampStr.$payload';
//       final expectedSignature = _computeHmacSha256(
//         signedPayload,
//         webhookSecret,
//       );

//       // Compare
//       return signatures.contains(expectedSignature);
//     } catch (e) {
//       return false;
//     }
//   }

//   String _computeHmacSha256(String message, String secret) {
//     final key = utf8.encode(secret);
//     final bytes = utf8.encode(message);
//     final hmac = Hmac(sha256, key);
//     return hmac.convert(bytes).toString();
//   }
// }
