import 'dart:async';
import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_session_handler.dart';

const org = '11111111-1111-4111-8111-111111111111';
const app = '22222222-2222-4222-8222-222222222222';
SuiteProductPrincipal principal({String organization = org}) =>
    SuiteProductPrincipal(
      organizationId: organization,
      tenantId: suiteTenantId(organization),
      subject: 'suite:verified-subject',
      email: 'owner@example.invalid',
      role: 'owner',
      revision: 2,
      applicationId: app,
      projectId: 'suite-$app',
    );
Request request({
  String method = 'GET',
  String path = '/api/suite/session',
  Map<String, String>? headers,
}) => Request(
  method,
  Uri.parse('https://product.example.invalid$path'),
  headers:
      headers ??
      {'authorization': 'Bearer suite-token', 'x-aortem-organization': org},
);

void main() {
  test(
    'one lookup at a time preserves database capacity and recovers',
    () async {
      final pending = Completer<SuiteProductPrincipal>();
      var calls = 0;
      final handler = suiteSessionHandler(
        resolve: (_, _) {
          calls++;
          return calls == 1 ? pending.future : Future.value(principal());
        },
      );
      final first = handler(request());
      expect((await handler(request())).statusCode, 429);
      expect(calls, 1);
      pending.completeError(StateError('authority unavailable'));
      expect((await first).statusCode, 503);
      expect((await handler(request())).statusCode, 200);
      expect(calls, 2);
    },
  );
  test(
    'returns mapped workspace without issuing a new login or legacy role',
    () async {
      var calls = 0;
      final handler = suiteSessionHandler(
        resolve: (token, organization) async {
          calls++;
          expect(token, 'suite-token');
          expect(organization, org);
          return principal();
        },
      );
      final response = await handler(request());
      expect(response.statusCode, 200);
      expect(response.headers['cache-control'], 'no-store');
      final body = jsonDecode(await response.readAsString()) as Map;
      expect(body['productKey'], 'dartcloudfunctions');
      expect(body['workspace'], {
        'applicationId': app,
        'projectId': 'suite-$app',
        'environments': ['development', 'production'],
      });
      expect(body.containsKey('token'), isFalse);
      expect(body.containsKey('email'), isFalse);
      expect(calls, 1);
    },
  );

  test('disabled and malformed requests never reach the authority', () async {
    expect(
      (await suiteSessionHandler(resolve: null)(request())).statusCode,
      503,
    );
    final handler = suiteSessionHandler(
      resolve: (_, _) async {
        fail('Malformed request must not contact authority');
      },
    );
    expect((await handler(request(method: 'POST'))).statusCode, 405);
    for (final headers in <Map<String, String>>[
      {},
      {'authorization': 'Bearer suite-token'},
      {'authorization': 'Bearer ', 'x-aortem-organization': org},
      {'authorization': 'Bearer bad token', 'x-aortem-organization': org},
      {
        'authorization': 'Bearer suite-token',
        'x-aortem-organization': 'legacy',
      },
    ]) {
      expect((await handler(request(headers: headers))).statusCode, 401);
    }
  });

  test(
    'revocation and authority failure are checked on each request',
    () async {
      var mode = 0;
      final handler = suiteSessionHandler(
        resolve: (_, _) async {
          if (mode == 1) throw SuiteAccessDenied();
          if (mode == 2) throw StateError('internal database details');
          return principal();
        },
      );
      expect((await handler(request())).statusCode, 200);
      mode = 1;
      expect((await handler(request())).statusCode, 403);
      mode = 2;
      final unavailable = await handler(request());
      expect(unavailable.statusCode, 503);
      expect(await unavailable.readAsString(), isNot(contains('database')));
    },
  );

  test(
    'foreign tenant, duplicated project selector and mismatched grant denied',
    () async {
      final handler = suiteSessionHandler(resolve: (_, _) async => principal());
      expect(
        (await handler(
          request(
            headers: {
              'authorization': 'Bearer suite-token',
              'x-aortem-organization': org,
              'x-tenant-id': 'foreign',
            },
          ),
        )).statusCode,
        403,
      );
      expect(
        (await handler(
          request(
            path: '/api/suite/session?projectId=suite-$app&projectId=foreign',
          ),
        )).statusCode,
        403,
      );
      final mismatched = suiteSessionHandler(
        resolve: (_, _) async => principal(organization: app),
      );
      expect((await mismatched(request())).statusCode, 403);
    },
  );

  test(
    'explicit suite requests never enter legacy billing or mutate resources',
    () async {
      var legacyCalls = 0;
      final handler = suiteCustomerBoundary(
        session: suiteSessionHandler(resolve: (_, _) async => principal()),
        legacy: (_) {
          legacyCalls++;
          return Response.ok('legacy');
        },
      );
      expect((await handler(request())).statusCode, 200);
      for (final path in [
        '/api/v1/projects',
        '/api/v1/functions',
        '/api/v1/billing',
        '/api/suite/session/other',
      ]) {
        expect(
          (await handler(request(method: 'POST', path: path))).statusCode,
          503,
        );
      }
      expect(legacyCalls, 0);
      expect(
        (await handler(
          request(path: '/api/v1/projects', headers: {}),
        )).statusCode,
        200,
      );
      expect(legacyCalls, 1);
    },
  );
}
