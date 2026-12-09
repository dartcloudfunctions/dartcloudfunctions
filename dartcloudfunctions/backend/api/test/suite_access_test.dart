import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';

const org = '11111111-1111-4111-8111-111111111111';
const app = '22222222-2222-4222-8222-222222222222';
const identity = SuiteUserIdentity(
  'firebase:aortem-prod',
  'uid',
  'owner@example.invalid',
);

class Local implements SuiteLocalAccessStore {
  String? currentRole = 'owner';
  int calls = 0;
  @override
  Future<SuiteLocalBinding?> binding(
    String organization,
    String tenant,
    int revision,
    SuiteUserIdentity user,
  ) async {
    calls++;
    expect(organization, org);
    expect(tenant, suiteTenantId(org));
    expect(revision, 3);
    expect(user.localSubject, identity.localSubject);
    return currentRole == null
        ? null
        : SuiteLocalBinding(currentRole!, app, 'suite-$app');
  }
}

Map<String, Object> grant([Map<String, Object> changes = const {}]) => {
  'organizationId': org,
  'productKey': 'dartcloudfunctions',
  'runtimeOwner': 'dartcloudfunctions',
  'included': true,
  'bindingAvailable': true,
  'provisioningStatus': 'active',
  'planCode': 'aortem_standard',
  'productTenantId': suiteTenantId(org),
  'contractRevision': 3,
  'organizationRole': 'owner',
  ...changes,
};

void main() {
  late Local local;
  late Map<String, Object> authority;
  late int status;
  late int calls;
  late SuiteAccessResolver resolver;
  setUp(() {
    local = Local();
    authority = grant();
    status = 200;
    calls = 0;
    resolver = SuiteAccessResolver(
      baseUrl: Uri.parse('https://suite.example.invalid'),
      verify: (token) async {
        if (token != 'verified-suite-token') throw SuiteAccessDenied();
        return identity;
      },
      local: local,
      clientFactory: () => MockClient((request) async {
        calls++;
        expect(
          request.url.toString(),
          'https://suite.example.invalid/v1/suite/organizations/$org/products/dartcloudfunctions/access',
        );
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer verified-suite-token');
        return http.Response(jsonEncode(authority), status);
      }),
    );
  });
  test(
    'fresh canonical and local grants are both required on every request',
    () async {
      final first = await resolver.resolve('verified-suite-token', org);
      expect(first.subject, identity.localSubject);
      expect(first.role, 'owner');
      expect(first.tenantId, suiteTenantId(org));
      expect(first.applicationId, app);
      expect(first.projectId, 'suite-$app');
      status = 403;
      await expectLater(
        resolver.resolve('verified-suite-token', org),
        throwsA(isA<SuiteAccessDenied>()),
      );
      expect(calls, 2);
      expect(local.calls, 1);
      status = 200;
      local.currentRole = null;
      await expectLater(
        resolver.resolve('verified-suite-token', org),
        throwsA(isA<SuiteAccessDenied>()),
      );
    },
  );
  test(
    'role is the intersection of current authority and local RBAC',
    () async {
      authority = grant({'organizationRole': 'viewer'});
      expect(
        (await resolver.resolve('verified-suite-token', org)).role,
        'viewer',
      );
      authority = grant();
      local.currentRole = 'admin';
      expect(
        (await resolver.resolve('verified-suite-token', org)).role,
        'admin',
      );
      authority = grant({'organizationRole': 'billing_admin'});
      expect(
        (await resolver.resolve('verified-suite-token', org)).role,
        'viewer',
      );
      local.currentRole = 'superadmin';
      await expectLater(
        resolver.resolve('verified-suite-token', org),
        throwsA(isA<SuiteAccessDenied>()),
      );
    },
  );
  test(
    'foreign, suspended, stale and malformed grants never reach product RBAC',
    () async {
      for (final changes in <Map<String, Object>>[
        {'organizationId': '22222222-2222-4222-8222-222222222222'},
        {'productKey': 'dartcodeai'},
        {'runtimeOwner': 'dartcodeai'},
        {'included': false},
        {'bindingAvailable': false},
        {'provisioningStatus': 'suspended'},
        {'planCode': 'aortem_enhanced'},
        {'productTenantId': 'legacy-tenant'},
        {'contractRevision': '3'},
        {'contractRevision': 0},
        {'organizationRole': 'superadmin'},
      ]) {
        authority = grant(changes);
        await expectLater(
          resolver.resolve('verified-suite-token', org),
          throwsA(isA<SuiteAccessDenied>()),
          reason: changes.keys.first,
        );
      }
      expect(local.calls, 0);
    },
  );
  test(
    'invalid token or organization cannot trigger network or local database',
    () async {
      for (final input in [
        ('', org),
        ('forged-token', org),
        ('verified-suite-token', '../admin'),
        ('token\nheader', org),
      ]) {
        await expectLater(
          resolver.resolve(input.$1, input.$2),
          throwsA(isA<SuiteAccessDenied>()),
        );
      }
      expect(calls, 0);
      expect(local.calls, 0);
      expect(
        const SuiteUserIdentity(
          'firebase:other-project',
          'uid',
          'owner@example.invalid',
        ).localSubject,
        isNot(identity.localSubject),
      );
      expect(
        const SuiteUserIdentity(
          'firebase:aortem-prod',
          'other-uid',
          'owner@example.invalid',
        ).localSubject,
        isNot(identity.localSubject),
      );
    },
  );
  test(
    'authority redirects, errors and oversized output fail closed',
    () async {
      for (final code in [301, 302, 429, 500, 503]) {
        status = code;
        await expectLater(
          resolver.resolve('verified-suite-token', org),
          throwsA(isA<SuiteAccessUnavailable>()),
        );
      }
      status = 200;
      authority['padding'] = 'x' * 8193;
      await expectLater(
        resolver.resolve('verified-suite-token', org),
        throwsA(isA<SuiteAccessUnavailable>()),
      );
      expect(local.calls, 0);
    },
  );
  test(
    'authority timeout closes its own client and never authorizes later',
    () async {
      final response = Completer<http.Response>();
      final client = ClosingClient((_) => response.future);
      resolver = SuiteAccessResolver(
        baseUrl: Uri.parse('https://suite.example.invalid'),
        verify: (_) async => identity,
        local: local,
        timeout: const Duration(milliseconds: 10),
        clientFactory: () => client,
      );
      await expectLater(
        resolver.resolve('verified-suite-token', org),
        throwsA(isA<SuiteAccessUnavailable>()),
      );
      expect(client.closed, isTrue);
      response.complete(http.Response(jsonEncode(grant()), 200));
      await Future<void>.delayed(Duration.zero);
      expect(local.calls, 0);
    },
  );
}

class ClosingClient extends MockClient {
  ClosingClient(super.fn);
  bool closed = false;
  @override
  void close() {
    closed = true;
    super.close();
  }
}
