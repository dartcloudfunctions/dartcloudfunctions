import 'dart:async';
import 'dart:convert';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_provisioning.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_provisioning_handler.dart';
import 'suite_provisioning_test.dart' show body, provider, parse;

Request request({
  String? token = 'trusted-worker',
  String? key,
  Object? data,
  int? length,
}) {
  final value = body();
  return Request(
    'POST',
    Uri.parse(
      'https://product.example.invalid/internal/aortem-suite/provision',
    ),
    headers: {
      if (token != null) 'authorization': 'Bearer $token',
      'content-type': 'application/json',
      'idempotency-key': key ?? value['idempotencyKey'] as String,
      if (length != null) 'content-length': '$length',
      'x-tenant-id': 'forged-existing-tenant',
      'x-role': 'superadmin',
    },
    body: data ?? jsonEncode(value),
  );
}

void main() {
  test(
    'disabled setup and browser callers cannot invoke provisioning',
    () async {
      var verifies = 0;
      var calls = 0;
      Handler handler(bool enabled) => suiteProvisioningHandler(
        enabled: enabled,
        provider: provider,
        verify: (token) async {
          verifies++;
          return token == 'trusted-worker';
        },
        provision: (input) async {
          calls++;
          return input.receipt;
        },
      );
      expect((await handler(false)(request())).statusCode, 503);
      expect(verifies, 0);
      for (final token in [null, 'browser-token']) {
        expect((await handler(true)(request(token: token))).statusCode, 401);
      }
      expect(calls, 0);
    },
  );
  test(
    'authenticated service uses only its validated body and durable key',
    () async {
      var calls = 0;
      final handler = suiteProvisioningHandler(
        enabled: true,
        provider: provider,
        verify: (token) async => token == 'trusted-worker',
        provision: (input) async {
          calls++;
          return input.receipt;
        },
      );
      final response = await handler(request());
      expect(response.statusCode, 200);
      expect(
        jsonDecode(await response.readAsString())['localTenantId'],
        parse(body()).tenantId,
      );
      expect(response.headers['cache-control'], 'no-store');
      expect((await handler(request(key: 'another-key'))).statusCode, 400);
      final forged = body()..['role'] = 'owner';
      expect(
        (await handler(request(data: jsonEncode(forged)))).statusCode,
        400,
      );
      expect(calls, 1);
    },
  );
  test(
    'concurrent requests use one setup connection and recover after completion',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();
      var calls = 0;
      final handler = suiteProvisioningHandler(
        enabled: true,
        provider: provider,
        verify: (_) async => true,
        provision: (input) async {
          calls++;
          if (calls == 1) {
            entered.complete();
            await release.future;
          }
          return input.receipt;
        },
      );
      final first = handler(request());
      await entered.future;
      expect((await handler(request())).statusCode, 429);
      expect(calls, 1);
      release.complete();
      expect((await first).statusCode, 200);
      expect((await handler(request())).statusCode, 200);
    },
  );
  test('oversized bodies are rejected before a database operation', () async {
    var calls = 0;
    final handler = suiteProvisioningHandler(
      enabled: true,
      provider: provider,
      verify: (_) async => true,
      provision: (input) async {
        calls++;
        return input.receipt;
      },
    );
    expect(
      (await handler(
        request(
          length: 65537,
          data: Stream<List<int>>.value(utf8.encode(jsonEncode(body()))),
        ),
      )).statusCode,
      413,
    );
    expect(
      (await handler(
        request(
          data: Stream<List<int>>.fromIterable([
            List.filled(40000, 32),
            List.filled(40000, 32),
          ]),
        ),
      )).statusCode,
      400,
    );
    expect(calls, 0);
  });
  test(
    'identity outages and database failures are retryable without leaking details',
    () async {
      final authFailure = suiteProvisioningHandler(
        enabled: true,
        provider: provider,
        verify: (_) async => throw StateError('private identity error'),
        provision: (input) async => input.receipt,
      );
      expect((await authFailure(request())).statusCode, 503);
      final dbFailure = suiteProvisioningHandler(
        enabled: true,
        provider: provider,
        verify: (_) async => true,
        provision: (_) async => throw StateError('private database error'),
      );
      final result = await dbFailure(request());
      expect(result.statusCode, 503);
      expect(await result.readAsString(), isNot(contains('private')));
      final conflict = suiteProvisioningHandler(
        enabled: true,
        provider: provider,
        verify: (_) async => true,
        provision: (_) async => throw SuiteProvisioningConflict(),
      );
      expect((await conflict(request())).statusCode, 409);
    },
  );
}
