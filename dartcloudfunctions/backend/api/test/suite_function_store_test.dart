import 'dart:io';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_function_store.dart';

void main() {
  final port = int.tryParse(
    Platform.environment['DCF_SUITE_TEST_PG_PORT'] ?? '',
  );
  final host = Platform.environment['DCF_SUITE_TEST_PG_HOST'] ?? '127.0.0.1';
  if (!['127.0.0.1', 'postgres'].contains(host)) {
    throw ArgumentError('Disposable PostgreSQL only');
  }
  group('scoped suite native function operations', () {
    late Connection db;
    late String schema;
    FunctionModel model(String id, {String name = 'Draft'}) => FunctionModel(
      id: id,
      projectId: 'suite-22222222-2222-4222-8222-222222222222',
      tenantId: 'suite-11111111-1111-4111-8111-111111111111',
      name: name,
      description: '',
      lastChangeBy: 'actor',
      accessManagement: 'http',
      codeFile: '',
      pubspecYamlFile: '',
      dockerFile: '',
      status: 'draft',
      createdAt: DateTime.now().toUtc(),
      updatedAt: DateTime.now().toUtc(),
    );
    Future<int> count(String table) async =>
        (await db.execute('SELECT count(*) FROM $table')).single.single as int;
    setUpAll(() async {
      db = await Connection.open(
        Endpoint(
          host: host,
          port: port!,
          database: 'postgres',
          username: 'postgres',
          password: Platform.environment['DCF_SUITE_TEST_PG_PASSWORD'],
        ),
        settings: const ConnectionSettings(
          sslMode: SslMode.disable,
          connectTimeout: Duration(seconds: 5),
          queryTimeout: Duration(seconds: 5),
        ),
      );
      schema = 'function_tx_${DateTime.now().microsecondsSinceEpoch}';
      await db.execute('CREATE SCHEMA $schema');
      await db.execute('SET search_path TO $schema');
      await db.execute('''CREATE TABLE functions (
        id text PRIMARY KEY, project_id text NOT NULL, tenant_id text NOT NULL,
        name text NOT NULL, description text, access_management text,
        pubspec_yaml text, code_file text, docker_file text, status text NOT NULL,
        endpoint text, last_change_by text, trigger_type text, runtime text,
        is_default boolean NOT NULL DEFAULT false,
        created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
      );
      CREATE TABLE deployments(id text PRIMARY KEY,function_id text,project_id text,
        status text,provider text,hosting_model text,endpoint text,
        created_at timestamptz DEFAULT now(),updated_at timestamptz DEFAULT now());
      CREATE TABLE test_receipts(id text PRIMARY KEY);
      ''', queryMode: QueryMode.simple);
    });
    setUp(() => db.execute('TRUNCATE functions,deployments,test_receipts'));
    tearDownAll(() async {
      await db.execute('DROP SCHEMA $schema CASCADE');
      await db.close();
    });

    SuiteProductPrincipal principal({String role = 'owner'}) =>
        SuiteProductPrincipal(
          organizationId: '11111111-1111-4111-8111-111111111111',
          tenantId: 'suite-11111111-1111-4111-8111-111111111111',
          subject: 'verified-owner',
          email: 'owner@example.invalid',
          role: role,
          revision: 1,
          applicationId: '22222222-2222-4222-8222-222222222222',
          projectId: 'suite-22222222-2222-4222-8222-222222222222',
        );
    FunctionModel changed(String id, Map<String, Object?> changes) =>
        FunctionModel.fromJson({...model(id).toJson(), ...changes});
    test(
      'native draft create, edit, read and delete stay in caller transaction',
      () async {
        await db.runTx((tx) async {
          final store = SuiteFunctionStore(tx, principal());
          expect(await store.storedBytes(), 0);
          await store.create(model('draft'));
          expect(await store.storedBytes(), greaterThan(0));
          expect((await store.list()).single.id, 'draft');
          expect(
            (await store.update(model('draft', name: 'Edited')))?.name,
            'Edited',
          );
          expect((await store.get('draft'))?.name, 'Edited');
          expect(await store.delete('draft'), true);
          expect(await store.storedBytes(), 0);
        });
        expect(await count('functions'), 0);
      },
    );
    test('viewer can read but cannot create, edit or delete', () async {
      await db.runTx(
        (tx) => SuiteFunctionStore(tx, principal()).create(model('draft')),
      );
      await db.runTx((tx) async {
        final store = SuiteFunctionStore(tx, principal(role: 'viewer'));
        expect((await store.list()).length, 1);
        expect((await store.get('draft'))?.id, 'draft');
        await expectLater(
          store.create(model('new')),
          throwsA(isA<SuiteAccessDenied>()),
        );
        await expectLater(
          store.update(model('draft')),
          throwsA(isA<SuiteAccessDenied>()),
        );
        await expectLater(
          store.delete('draft'),
          throwsA(isA<SuiteAccessDenied>()),
        );
      });
      expect(await count('functions'), 1);
    });
    test('summary pagination excludes source and foreign records', () async {
      await db.runTx((tx) async {
        final store = SuiteFunctionStore(tx, principal());
        for (var n = 0; n < 52; n++) {
          await store.create(model('draft-${n.toString().padLeft(3, '0')}'));
        }
        await FunctionRepositoryImpl.inTransaction(tx).create(
          changed('foreign', {'tenant_id': 'foreign', 'project_id': 'foreign'}),
        );
        final first = await store.listSummaries();
        expect(first, hasLength(51));
        expect(first.first['id'], 'draft-000');
        expect(first.first.containsKey('code_file'), isFalse);
        final next = await store.listSummaries(
          after: first[49]['id'] as String,
        );
        expect(next.map((r) => r['id']), ['draft-050', 'draft-051']);
      });
    });
    test(
      'foreign function IDs return no resource and cannot mutate data',
      () async {
        await db.runTx(
          (tx) => FunctionRepositoryImpl.inTransaction(tx).create(
            changed('foreign', {
              'tenant_id': 'foreign-tenant',
              'project_id': 'foreign-project',
            }),
          ),
        );
        await db.runTx((tx) async {
          final store = SuiteFunctionStore(tx, principal());
          expect(await store.list(), isEmpty);
          expect(await store.get('foreign'), isNull);
          expect(await store.update(model('foreign')), isNull);
          expect(await store.delete('foreign'), false);
          expect(await store.storedBytes(), 0);
        });
        expect(await count('functions'), 1);
      },
    );
    test('caller cannot choose another tenant or project', () async {
      await db.runTx((tx) async {
        final store = SuiteFunctionStore(tx, principal());
        for (final fields in [
          {'tenant_id': 'foreign'},
          {'project_id': 'foreign'},
        ]) {
          await expectLater(
            store.create(changed('bad', fields)),
            throwsA(isA<SuiteAccessDenied>()),
          );
          await expectLater(
            store.update(changed('bad', fields)),
            throwsA(isA<SuiteAccessDenied>()),
          );
        }
      });
      expect(await count('functions'), 0);
    });
    test(
      'draft path cannot manufacture deployment status or endpoint',
      () async {
        await db.runTx((tx) async {
          final store = SuiteFunctionStore(tx, principal());
          for (final fields in [
            {'status': 'deployed'},
            {'endpoint': 'https://example.invalid'},
            {'is_default': true},
          ]) {
            await expectLater(
              store.create(changed('bad', fields)),
              throwsA(isA<SuiteFunctionConflict>()),
            );
          }
        });
        expect(await count('functions'), 0);
      },
    );
    test('active deployment protects draft editing and deletion', () async {
      await db.runTx(
        (tx) => SuiteFunctionStore(tx, principal()).create(model('draft')),
      );
      await db.execute(
        "INSERT INTO deployments(id,function_id,project_id,status) VALUES('deploy','draft','suite-22222222-2222-4222-8222-222222222222','running')",
      );
      await db.runTx((tx) async {
        final store = SuiteFunctionStore(tx, principal());
        await expectLater(
          store.update(model('draft', name: 'Changed')),
          throwsA(isA<SuiteFunctionConflict>()),
        );
        await expectLater(
          store.delete('draft'),
          throwsA(isA<SuiteFunctionConflict>()),
        );
      });
      expect(
        (await db.execute('SELECT name FROM functions')).single.single,
        'Draft',
      );
    });
    test('outer usage failure rolls back scoped native changes', () async {
      await expectLater(
        db.runTx((tx) async {
          await SuiteFunctionStore(tx, principal()).create(model('rollback'));
          throw StateError('resource allowance denied');
        }),
        throwsStateError,
      );
      expect(await count('functions'), 0);
    });
    test(
      'storage measurement includes code and all persisted row metadata',
      () async {
        await db.runTx((tx) async {
          final store = SuiteFunctionStore(tx, principal());
          await store.create(changed('code', {'code_file': 'hello'}));
          final expected = (await tx.execute(
            'SELECT sum(octet_length(to_jsonb(f)::text))::bigint FROM functions f',
          )).single.single;
          expect(await store.storedBytes(), expected);
          expect(await store.storedBytes(), greaterThan(5));
        });
      },
    );
  }, skip: port == null);
}
