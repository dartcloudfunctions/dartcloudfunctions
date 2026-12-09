import 'dart:async';
import 'dart:convert';
import 'package:ds_shelf/ds_shelf.dart';
import 'suite_provisioning.dart';

typedef SuiteWorkloadVerifier = Future<bool> Function(String token);
typedef SuiteProvision =
    Future<Map<String, Object>> Function(SuiteProvisioningRequest request);

/// Exact internal route, authenticated independently of customer/staff sign-in.
/// Disabled until the complete suite runtime release is accepted and configured.
Handler suiteProvisioningHandler({
  required bool enabled,
  required String provider,
  required SuiteWorkloadVerifier verify,
  required SuiteProvision provision,
}) {
  var busy = false;
  Response reply(int status, String code) => Response(
    status,
    body: jsonEncode({'error': code}),
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );
  return (Request request) async {
    if (!enabled) return reply(503, 'SUITE_SETUP_UNAVAILABLE');
    if (request.method != 'POST') return reply(405, 'METHOD_NOT_ALLOWED');
    final auth = request.headers['authorization'];
    if (auth == null || !auth.startsWith('Bearer ') || auth.length > 8200)
      return reply(401, 'WORKLOAD_IDENTITY_REQUIRED');
    try {
      if (!await verify(auth.substring(7)))
        return reply(401, 'WORKLOAD_IDENTITY_REQUIRED');
    } catch (_) {
      return reply(503, 'WORKLOAD_IDENTITY_UNAVAILABLE');
    }
    if (busy) return reply(429, 'SETUP_CAPACITY_BUSY');
    busy = true;
    try {
      if (request.headers['content-type']?.split(';').first.trim() !=
          'application/json')
        return reply(415, 'JSON_REQUIRED');
      final declared = int.tryParse(request.headers['content-length'] ?? '');
      if (declared != null && declared > 65536)
        return reply(413, 'BODY_TOO_LARGE');
      final input = SuiteProvisioningRequest.parse(
        await _read(request),
        provider: provider,
      );
      if (request.headers['idempotency-key'] != input.key)
        return reply(400, 'IDEMPOTENCY_KEY_MISMATCH');
      final receipt = await provision(input);
      return Response.ok(
        jsonEncode(receipt),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
      );
    } on FormatException {
      return reply(400, 'INVALID_SETUP_REQUEST');
    } on SuiteProvisioningConflict {
      return reply(409, 'SETUP_CONFLICT');
    } catch (_) {
      // A connection may fail after commit. Retrying uses the same durable key.
      return reply(503, 'SETUP_TEMPORARILY_UNAVAILABLE');
    } finally {
      busy = false;
    }
  };
}

Future<Object?> _read(Request request) async {
  final iterator = StreamIterator(request.read());
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  final bytes = <int>[];
  try {
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero)
        throw TimeoutException('Setup request deadline');
      if (!await iterator.moveNext().timeout(remaining)) break;
      if (bytes.length + iterator.current.length > 65536)
        throw const FormatException('Request exceeds bound');
      bytes.addAll(iterator.current);
    }
    return jsonDecode(utf8.decode(bytes));
  } finally {
    await iterator.cancel();
  }
}
