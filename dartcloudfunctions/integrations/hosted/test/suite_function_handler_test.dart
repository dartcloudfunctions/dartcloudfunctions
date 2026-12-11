import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';
import 'package:dcf_hosted_integrations/suite_function_handler.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_session_handler.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:platform_suite_runtime/platform_suite_runtime.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  final port = int.tryParse(
    Platform.environment['DCF_SUITE_TEST_PG_PORT'] ?? '',
  );
  final host = Platform.environment['DCF_SUITE_TEST_PG_HOST'] ?? '127.0.0.1';
  if (port == null || !['127.0.0.1', 'postgres'].contains(host)) {
    throw StateError(
      'Disposable PostgreSQL required for suite operation tests',
    );
  }
  const org = '11111111-1111-4111-8111-111111111111';
  const app = '22222222-2222-4222-8222-222222222222';
  late String schema;
  late Connection db;
  late Handler handler;
  var role = 'owner';
  var denied = false;
  var failCompletion = false;
  var storage = 1048576;
  var outbound = 1048576;
  var resolveCalls = 0;
  Completer<void>? pauseResolve;
  final admissions = <Map<String, dynamic>>[];
  final completions = <Map<String, dynamic>>[];
  Future<Connection> connect() async {
    final c = await Connection.open(
      Endpoint(
        host: host,
        port: port,
        database: 'postgres',
        username: 'postgres',
        password: Platform.environment['DCF_SUITE_TEST_PG_PASSWORD'],
      ),
      settings: const ConnectionSettings(
        sslMode: SslMode.disable,
        queryTimeout: Duration(seconds: 5),
      ),
    );
    await c.execute('SET search_path TO $schema');
    return c;
  }

  Future<int> count(String table) async =>
      (await db.execute('SELECT count(*) FROM $table')).single.single as int;
  Request request(
    String method, {
    String suffix = '',
    Object? body,
    Map<String, String>? headers,
  }) => Request(
    method,
    Uri.parse('https://product.example/api/suite/functions$suffix'),
    headers:
        headers ??
        {
          'authorization': 'Bearer verified-customer',
          'x-aortem-organization': org,
          'content-type': 'application/json',
        },
    body: body == null ? null : jsonEncode(body),
  );
  Future<Map<String, dynamic>> json(Response response) async =>
      jsonDecode(await response.readAsString()) as Map<String, dynamic>;
  setUp(() async {
    role = 'owner';
    denied = false;
    failCompletion = false;
    storage = 1048576;
    outbound = 1048576;
    resolveCalls = 0;
    pauseResolve = null;
    admissions.clear();
    completions.clear();
    schema = 'function_http_${DateTime.now().microsecondsSinceEpoch}';
    db = await connect();
    await db.execute('CREATE SCHEMA $schema');
    await db.execute('''
      CREATE TABLE aortem_suite_tenants(organization_id uuid PRIMARY KEY,tenant_id text,status text,contract_revision bigint);
      INSERT INTO aortem_suite_tenants VALUES('$org','suite-$org','provisioned',1);
      CREATE TABLE functions(id text PRIMARY KEY,project_id text NOT NULL,tenant_id text NOT NULL,
        name text NOT NULL,description text,access_management text,pubspec_yaml text,code_file text,
        docker_file text,status text NOT NULL,endpoint text,last_change_by text,trigger_type text,
        runtime text,is_default boolean NOT NULL DEFAULT false,
        created_at timestamptz DEFAULT now(),updated_at timestamptz DEFAULT now());
      CREATE TABLE deployments(id text PRIMARY KEY,function_id text,project_id text,status text,
        provider text,hosting_model text,endpoint text,created_at timestamptz DEFAULT now(),updated_at timestamptz DEFAULT now());
      ''', queryMode: QueryMode.simple);
    await db.execute(
      await File(
        '../../backend/infrastructure/sql/20260929_suite_resource_journal.sql',
      ).readAsString(),
      queryMode: QueryMode.simple,
    );
    await db.execute(
      (await File(
        '../../backend/infrastructure/sql/20260930_suite_journal_pruning.sql',
      ).readAsString()).replaceAll('public.', '$schema.'),
      queryMode: QueryMode.simple,
    );
    final journal = PostgresSuiteResourceJournal(
      connect,
      product: SuiteRuntimeProduct.dartcloudfunctions,
      measureStoredBytes: (tx, scope) async =>
          (await tx.execute(
                Sql.named(
                  'SELECT coalesce(sum(octet_length(to_jsonb(f)::text)),0)::bigint FROM functions f WHERE tenant_id=@tenant',
                ),
                parameters: {'tenant': scope.tenantId},
              )).single.single
              as int,
    );
    final client = SuiteResourceClient(
      authority: Uri.parse('https://authority.example'),
      product: SuiteRuntimeProduct.dartcloudfunctions,
      workloadToken: (_) async => 'workload',
      clientFactory: () => MockClient((r) async {
        final value = jsonDecode(r.body) as Map<String, dynamic>;
        if (r.url.path.endsWith('/admit')) {
          admissions.add(value);
          if (denied)
            return http.Response(
              jsonEncode({'error': 'SHARED_RESOURCE_LIMIT_REACHED'}),
              429,
            );
          return http.Response(
            jsonEncode({
              'admitted': true,
              'requestId': value['requestId'],
              'maximumStoredBytes': value['operation'] == 'read' ? 0 : storage,
              'maximumOutboundBytes': outbound,
              'background': false,
            }),
            200,
          );
        }
        if (failCompletion) throw const SocketException('lost acknowledgement');
        completions.add(value);
        return http.Response(
          jsonEncode({'recorded': true, 'requestId': value['requestId']}),
          200,
        );
      }),
    );
    handler = suiteFunctionHandler(
      resolve: (token, organization) async {
        resolveCalls++;
        expect(token, 'verified-customer');
        expect(organization, org);
        if (pauseResolve != null) await pauseResolve!.future;
        return SuiteProductPrincipal(
          organizationId: org,
          tenantId: 'suite-$org',
          subject: 'verified-actor',
          email: 'owner@example.invalid',
          role: role,
          revision: 1,
          applicationId: app,
          projectId: 'suite-$app',
        );
      },
      executor: SuiteResourceExecutor(journal, client),
    );
  });
  tearDown(() async {
    await db.execute('DROP SCHEMA $schema CASCADE');
    await db.close();
  });

  test(
    'create, reload, edit and delete persist native data with usage receipts',
    () async {
      final created = await handler(
        request('POST', body: {'name': 'First', 'code_file': 'void main() {}'}),
      );
      expect(created.statusCode, 201);
      final value = await json(created);
      final id = value['id'] as String;
      expect(value['tenant_id'], 'suite-$org');
      expect(value['project_id'], 'suite-$app');
      expect(value['last_change_by'], 'verified-actor');
      expect(value['status'], 'draft');
      expect(await count('functions'), 1);
      expect(
        (await json(await handler(request('GET'))))['functions'],
        hasLength(1),
      );
      expect(
        (await json(await handler(request('GET', suffix: '/$id'))))['name'],
        'First',
      );
      expect(
        (await json(
          await handler(
            request('PUT', suffix: '/$id', body: {'name': 'Edited'}),
          ),
        ))['name'],
        'Edited',
      );
      expect(
        (await handler(request('DELETE', suffix: '/$id'))).statusCode,
        200,
      );
      expect(await count('functions'), 0);
      expect((await handler(request('GET', suffix: '/$id'))).statusCode, 404);
      expect(resolveCalls, 6);
      expect(admissions.map((a) => a['operation']).toList(), [
        'management',
        'read',
        'read',
        'management',
        'management',
        'read',
      ]);
      expect(
        completions.where((a) => a.containsKey('outboundBytes')).length,
        6,
      );
      expect(await count('aortem_suite_storage_deletions'), greaterThan(0));
    },
  );
  test('viewer and caller-selected ownership cannot create data', () async {
    role = 'viewer';
    expect(
      (await handler(request('POST', body: {'name': 'No'}))).statusCode,
      403,
    );
    role = 'owner';
    for (final field in [
      'tenant_id',
      'project_id',
      'id',
      'status',
      'endpoint',
      'last_change_by',
    ]) {
      expect(
        (await handler(
          request('POST', body: {'name': 'No', field: 'forged'}),
        )).statusCode,
        400,
      );
    }
    expect(admissions, isEmpty);
    expect(await count('functions'), 0);
  });
  test(
    'large drafts remain readable through a small workspace summary list',
    () async {
      for (var n = 0; n < 3; n++) {
        expect(
          (await handler(
            request(
              'POST',
              body: {'name': 'Large $n', 'code_file': 'x' * 500000},
            ),
          )).statusCode,
          201,
        );
      }
      final response = await handler(request('GET'));
      expect(response.statusCode, 200);
      final text = await response.readAsString();
      expect(utf8.encode(text).length, lessThan(4096));
      expect((jsonDecode(text) as Map)['functions'], hasLength(3));
      expect(text.contains('code_file'), isFalse);
    },
  );
  test(
    'foreign identifiers disclose no function and cannot edit or delete it',
    () async {
      await db.execute(
        "INSERT INTO functions(id,project_id,tenant_id,name,status) VALUES('foreign','foreign','foreign','Secret','draft')",
      );
      for (final method in ['GET', 'PUT', 'DELETE']) {
        expect(
          (await handler(
            request(
              method,
              suffix: '/foreign',
              body: method == 'PUT' ? {'name': 'changed'} : null,
            ),
          )).statusCode,
          404,
        );
      }
      expect(
        (await db.execute(
          "SELECT name FROM functions WHERE id='foreign'",
        )).single.single,
        'Secret',
      );
    },
  );
  test('admission denial performs no native operation', () async {
    denied = true;
    expect(
      (await handler(request('POST', body: {'name': 'Denied'}))).statusCode,
      429,
    );
    expect(await count('functions'), 0);
    expect(
      (await db.execute(
        'SELECT status FROM aortem_suite_resource_attempts',
      )).single.single,
      'denied',
    );
  });
  test('insufficient admitted storage rolls back native writes', () async {
    storage = 1;
    expect(
      (await handler(request('POST', body: {'name': 'Too large'}))).statusCode,
      503,
    );
    expect(await count('functions'), 0);
  });
  test('insufficient admitted egress rolls back native writes', () async {
    outbound = 1;
    expect(
      (await handler(request('POST', body: {'name': 'Too large'}))).statusCode,
      503,
    );
    expect(await count('functions'), 0);
  });
  test(
    'lost completion acknowledgement does not repeat a committed write',
    () async {
      failCompletion = true;
      final response = await handler(request('POST', body: {'name': 'Once'}));
      expect(response.statusCode, 201);
      expect(await count('functions'), 1);
      expect(
        (await db.execute(
          'SELECT status FROM aortem_suite_resource_attempts',
        )).single.single,
        'committed',
      );
      failCompletion = false;
      expect((await handler(request('GET'))).statusCode, 200);
      expect(await count('functions'), 1);
      expect(
        (await db.execute(
          "SELECT count(*) FROM aortem_suite_resource_attempts WHERE status='committed'",
        )).single.single,
        0,
      );
    },
  );
  test('deployed functions cannot be changed by the draft path', () async {
    final value = await json(
      await handler(request('POST', body: {'name': 'Protected'})),
    );
    final id = value['id'] as String;
    expect(completions.first['outboundBytes'], greaterThan(4096));
    await db.execute(
      Sql.named(
        "INSERT INTO deployments(id,function_id,project_id,status) VALUES('deployment',@id,@project,'running')",
      ),
      parameters: {'id': id, 'project': 'suite-$app'},
    );
    expect(
      (await handler(
        request('PUT', suffix: '/$id', body: {'name': 'No'}),
      )).statusCode,
      409,
    );
    expect((await handler(request('DELETE', suffix: '/$id'))).statusCode, 409);
    expect(
      (await db.execute('SELECT name FROM functions')).single.single,
      'Protected',
    );
  });
  test(
    'one in-flight operation preserves connection capacity and releases on completion',
    () async {
      pauseResolve = Completer<void>();
      final first = handler(request('GET'));
      expect((await handler(request('GET'))).statusCode, 429);
      pauseResolve!.complete();
      expect((await first).statusCode, 200);
      expect((await handler(request('GET'))).statusCode, 200);
    },
  );
  test('disabled exact routes never fall into legacy authentication', () async {
    final boundary = suiteCustomerBoundary(
      session: (_) => Response.ok('session'),
      legacy: (_) {
        fail('Suite route reached legacy handler');
      },
    );
    expect((await boundary(request('GET', headers: {}))).statusCode, 503);
    expect((await handler(request('GET', headers: {}))).statusCode, 401);
    expect(admissions, isEmpty);
  });
  test(
    'oversized and malformed bodies are rejected before admission',
    () async {
      expect(
        (await handler(
          request('POST', body: {'name': 'Large', 'code_file': 'x' * 1048576}),
        )).statusCode,
        413,
      );
      expect(
        (await handler(request('POST', body: {'name': 42}))).statusCode,
        400,
      );
      expect(
        (await handler(
          request('GET', suffix: '?projectId=foreign'),
        )).statusCode,
        403,
      );
      expect(admissions, isEmpty);
    },
  );
}
