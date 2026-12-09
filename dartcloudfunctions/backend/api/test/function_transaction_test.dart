import 'dart:io';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  final port = int.tryParse(
    Platform.environment['DCF_SUITE_TEST_PG_PORT'] ?? '',
  );
  final host = Platform.environment['DCF_SUITE_TEST_PG_HOST'] ?? '127.0.0.1';
  if (!['127.0.0.1', 'postgres'].contains(host)) {
    throw ArgumentError('Disposable PostgreSQL only');
  }
  group('function repository caller-owned transaction', () {
    late Connection db;
    late String schema;
    FunctionModel model(String id, {String name = 'Draft'}) => FunctionModel(
      id: id,
      projectId: 'project',
      tenantId: 'tenant',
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
    test('function and caller receipt commit together', () async {
      await db.runTx((tx) async {
        final repository = FunctionRepositoryImpl.inTransaction(tx);
        await repository.create(model('committed'));
        expect((await repository.getById('committed'))?.name, 'Draft');
        expect(await repository.listByProject('project'), hasLength(1));
        await tx.execute("INSERT INTO test_receipts VALUES('committed')");
      });
      expect(await count('functions'), 1);
      expect(await count('test_receipts'), 1);
    });
    test('caller failure rolls back both function and receipt', () async {
      await expectLater(
        db.runTx((tx) async {
          await FunctionRepositoryImpl.inTransaction(
            tx,
          ).create(model('rolled-back'));
          await tx.execute("INSERT INTO test_receipts VALUES('rolled-back')");
          throw StateError('receipt delivery interrupted before commit');
        }),
        throwsStateError,
      );
      expect(await count('functions'), 0);
      expect(await count('test_receipts'), 0);
      expect((await db.execute('SELECT 1')).single.single, 1);
    });
    test(
      'updates and deletes use the caller transaction and can roll back',
      () async {
        await db.runTx(
          (tx) => FunctionRepositoryImpl.inTransaction(
            tx,
          ).create(model('existing')),
        );
        await expectLater(
          db.runTx((tx) async {
            final repository = FunctionRepositoryImpl.inTransaction(tx);
            await repository.update(model('existing', name: 'Changed'));
            await repository.updateStatus('existing', 'building');
            await repository.updateStatusAndEndpoint(
              'existing',
              'draft',
              'https://example.invalid',
            );
            await repository.updateEndpoint(
              'existing',
              'https://example.invalid/new',
            );
            expect((await repository.getById('existing'))?.name, 'Changed');
            expect(await repository.delete('existing'), isTrue);
            expect(await repository.getById('existing'), isNull);
            throw StateError('rollback');
          }),
          throwsStateError,
        );
        final row = (await db.execute(
          'SELECT name,status,endpoint FROM functions',
        )).single;
        expect(row, ['Draft', 'draft', null]);
      },
    );
    test(
      'default selection and reads do not close the shared transaction',
      () async {
        await db.runTx((tx) async {
          final repository = FunctionRepositoryImpl.inTransaction(tx);
          await repository.save(model('first'));
          await repository.save(model('second'));
          await repository.setDefaultFunction(
            tenantId: 'tenant',
            functionId: 'first',
            maxDefaults: 1,
          );
          await repository.setDefaultFunction(
            tenantId: 'tenant',
            functionId: 'second',
            maxDefaults: 1,
          );
          expect(
            (await repository.listDefaultFunctions(
              tenantId: 'tenant',
              projectId: 'project',
            )).single.id,
            'second',
          );
          expect(await repository.listByTenant('tenant'), hasLength(2));
          expect(await repository.listDeployedFunctions('project'), isEmpty);
          expect(await repository.listNonDraftFunctions('project'), isEmpty);
          expect((await tx.execute('SELECT 1')).single.single, 1);
        });
        expect(await count('functions'), 2);
      },
    );
    test(
      'a handled repository failure leaves transaction ownership with caller',
      () async {
        await db.runTx((tx) async {
          final repository = FunctionRepositoryImpl.inTransaction(tx);
          await expectLater(
            repository.update(model('absent')),
            throwsException,
          );
          await repository.create(model('after-missing-update'));
          await tx.execute("INSERT INTO test_receipts VALUES('still-open')");
        });
        expect(await count('functions'), 1);
        expect(await count('test_receipts'), 1);
      },
    );
  }, skip: port == null);
}
