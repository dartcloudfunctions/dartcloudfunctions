import 'dart:io';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_provisioning.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';

const org = '11111111-1111-4111-8111-111111111111';
const app = '22222222-2222-4222-8222-222222222222';
const provider = 'firebase:aortem-prod';
Map<String, dynamic> body() => {
  'organizationId': org,
  'product': 'dartcloudfunctions',
  'contractRevision': 1,
  'idempotencyKey': 'suite:$org:dartcloudfunctions:1',
  'input': {
    'organizationName': 'Suite test',
    'plan': 'aortem_standard',
    'applications': [
      {'id': app, 'name': 'QA application'},
    ],
    'members': [
      {
        'provider': provider,
        'subject': 'owner-uid',
        'email': 'owner@example.invalid',
        'role': 'owner',
      },
      {
        'provider': provider,
        'subject': 'billing-uid',
        'email': 'billing@example.invalid',
        'role': 'billing_admin',
      },
    ],
  },
};
SuiteProvisioningRequest parse(Map<String, dynamic> value) =>
    SuiteProvisioningRequest.parse(value, provider: provider);

void main() {
  test('strict input rejects caller-selected ownership and capacity', () {
    final input = parse(body());
    expect(input.tenantId, 'suite-$org');
    expect(input.projectId, 'suite-$app');
    for (final change in <void Function(Map<String, dynamic>)>[
      (v) => v['product'] = 'dartstream',
      (v) => v['localTenantId'] = 'legacy',
      (v) => v['input']['plan'] = 'aortem_enhanced',
      (v) => v['input']['applications'].add({'id': org, 'name': 'extra'}),
      (v) => v['input']['members'][0]['provider'] = 'firebase:another',
      (v) => v['input']['members'][0]['role'] = 'viewer',
      (v) => v['input']['members'].add(v['input']['members'][0]),
    ]) {
      final value = body();
      change(value);
      expect(() => parse(value), throwsFormatException);
    }
  });
  test('fingerprint is stable across ordering and detects changed roles', () {
    final value = body();
    final first = parse(value);
    value['input']['members'] = (value['input']['members'] as List).reversed
        .toList();
    expect(parse(value).fingerprint, first.fingerprint);
    value['input']['members'][0]['role'] = 'admin';
    expect(parse(value).fingerprint, isNot(first.fingerprint));
  });

  final port = int.tryParse(
    Platform.environment['DCF_SUITE_TEST_PG_PORT'] ?? '',
  );
  final host = Platform.environment['DCF_SUITE_TEST_PG_HOST'] ?? '127.0.0.1';
  if (!['127.0.0.1', 'postgres'].contains(host))
    throw ArgumentError('Disposable PostgreSQL only');
  group(
    'real native schema transaction',
    () {
      late Connection db;
      late String schema, role;
      late PostgresSuiteProvisioner provisioner;
      Future<Connection> connect({bool runtime = false}) async {
        final c = await Connection.open(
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
        await c.execute('SET search_path TO $schema');
        if (runtime) await c.execute('SET ROLE $role');
        return c;
      }

      setUpAll(() async {
        schema = 'suite_dcf_${DateTime.now().microsecondsSinceEpoch}';
        role = '${schema}_runtime';
        db = await connect();
        await db.execute('CREATE SCHEMA $schema');
        await db.execute('CREATE ROLE $role NOLOGIN');
        await db.execute(
          await File(
            'api/test/fixtures/suite_provisioning_baseline.sql',
          ).readAsString(),
          queryMode: QueryMode.simple,
        );
        await db.execute(
          await File(
            'infrastructure/sql/20260928_suite_provisioning.sql',
          ).readAsString(),
          queryMode: QueryMode.simple,
        );
        await db.execute('GRANT USAGE ON SCHEMA $schema TO $role');
        await db.execute(
          'GRANT SELECT,INSERT ON ALL TABLES IN SCHEMA $schema TO $role',
        );
        provisioner = PostgresSuiteProvisioner(() => connect(runtime: true));
      });
      tearDownAll(() async {
        await db.execute('DROP SCHEMA $schema CASCADE');
        await db.execute('DROP ROLE $role');
        await db.close();
      });
      setUp(() async {
        await db.execute(
          'TRUNCATE tenants,projects,aortem_suite_tenants,aortem_suite_memberships,aortem_suite_applications CASCADE',
        );
      });
      Future<int> count(String table) async =>
          (await db.execute('SELECT count(*)::int FROM $table')).single.single
              as int;

      const user = SuiteUserIdentity(
        provider,
        'owner-uid',
        'owner@example.invalid',
      );
      Future<SuiteLocalBinding?> binding({
        SuiteUserIdentity identity = user,
        int revision = 1,
        String organization = org,
      }) => PostgresSuiteLocalAccessStore(
        () => connect(runtime: true),
      ).binding(organization, suiteTenantId(organization), revision, identity);

      test(
        'customer access requires mapped subject and matching revision',
        () async {
          await provisioner.provision(parse(body()));
          final access = await binding();
          expect(access?.applicationId, app);
          expect(access?.projectId, 'suite-$app');
          expect(access?.role, 'owner');
          expect(await binding(revision: 2), isNull);
          expect(await binding(organization: app), isNull);
          expect(
            await binding(
              identity: const SuiteUserIdentity(
                provider,
                'other-uid',
                'owner@example.invalid',
              ),
            ),
            isNull,
          );
          expect(
            await binding(
              identity: const SuiteUserIdentity(
                'firebase:another-project',
                'owner-uid',
                'owner@example.invalid',
              ),
            ),
            isNull,
          );
          final viewer = await binding(
            identity: const SuiteUserIdentity(
              provider,
              'billing-uid',
              'billing@example.invalid',
            ),
          );
          expect(viewer?.role, 'viewer');
        },
      );

      test(
        'customer access rejects revoked and damaged local membership',
        () async {
          await provisioner.provision(parse(body()));
          await db.execute(
            "UPDATE aortem_suite_memberships SET local_subject='forged' WHERE external_subject='owner-uid'",
          );
          expect(await binding(), isNull);
          await db.execute('DELETE FROM aortem_suite_memberships');
          expect(await binding(), isNull);
        },
      );

      test(
        'customer access checks native tenant, project and both environments',
        () async {
          for (final sql in [
            'UPDATE tenants SET is_active=false',
            'UPDATE tenants SET is_sandbox=true',
            'UPDATE projects SET is_sandbox=true',
            'UPDATE projects SET is_default=false',
            "UPDATE projects SET uid='unrelated-owner'",
            "UPDATE projects SET tenant_id='unrelated-tenant'",
            "UPDATE tenants SET primary_email='legacy@example.invalid'",
            "UPDATE tenants SET environments='[\"development\"]'::jsonb",
            "UPDATE tenants SET subscription=jsonb_set(subscription,'{plan}','\"enhanced\"')",
            "UPDATE tenants SET subscription=jsonb_set(subscription,'{source}','\"standalone\"')",
            "UPDATE tenants SET subscription=jsonb_set(subscription,'{status}','\"suspended\"')",
          ]) {
            await db.execute(
              'TRUNCATE tenants,projects,aortem_suite_tenants,aortem_suite_memberships,aortem_suite_applications CASCADE',
            );
            await provisioner.provision(parse(body()));
            expect(await binding(), isNotNull);
            await db.execute(sql);
            expect(await binding(), isNull, reason: sql);
          }
        },
      );

      test(
        'one tenant and project on replay, with narrow grants and both environments',
        () async {
          final input = parse(body());
          expect(await provisioner.provision(input), input.receipt);
          expect(await provisioner.provision(input), input.receipt);
          expect(await count('tenants'), 1);
          expect(await count('projects'), 1);
          final tenant = (await db.execute(
            'SELECT * FROM tenants',
          )).single.toColumnMap();
          expect(tenant['environments'], ['development', 'production']);
          expect(tenant['primary_email'], 'suite+$org@accounts.invalid');
          expect(tenant['stripe_customer_id'], isNull);
          expect(tenant['gcs_bucket_name'], isNull);
          final project = (await db.execute(
            'SELECT * FROM projects',
          )).single.toColumnMap();
          expect(project['uid'], tenant['owner_id']);
          expect(project['project_name'], 'QA application');
          expect(project['is_sandbox'], isFalse);
          expect(project['is_default'], isTrue);
          final roles = await db.execute(
            'SELECT external_subject,role FROM aortem_suite_memberships ORDER BY external_subject',
          );
          expect(roles.map((row) => row.toList()).toList(), [
            ['billing-uid', 'viewer'],
            ['owner-uid', 'owner'],
          ]);
        },
      );
      test(
        'legacy contact email does not attach or overwrite an existing tenant',
        () async {
          await db.execute(
            "INSERT INTO tenants(id,name,primary_email,owner_id) VALUES('legacy','Existing','owner@example.invalid','legacy-owner')",
          );
          await provisioner.provision(parse(body()));
          expect(await count('tenants'), 2);
          expect(
            (await db.execute(
              "SELECT owner_id FROM tenants WHERE id='legacy'",
            )).single.single,
            'legacy-owner',
          );
        },
      );
      test(
        'project collision rolls back tenant, membership and receipt',
        () async {
          await db.execute(
            "INSERT INTO projects(id,uid,organization_name,project_name) VALUES('suite-$app','legacy','Existing','Unrelated')",
          );
          await expectLater(
            provisioner.provision(parse(body())),
            throwsA(isA<ServerException>()),
          );
          expect(await count('tenants'), 0);
          expect(await count('aortem_suite_tenants'), 0);
          expect(await count('aortem_suite_memberships'), 0);
          expect(await count('projects'), 1);
        },
      );
      test(
        'changed input and suspended or damaged mapping cannot return ready',
        () async {
          final input = parse(body());
          await provisioner.provision(input);
          final changed = body();
          changed['input']['organizationName'] = 'Changed';
          await expectLater(
            provisioner.provision(parse(changed)),
            throwsA(isA<SuiteProvisioningConflict>()),
          );
          await db.execute("UPDATE projects SET is_sandbox=true");
          await expectLater(
            provisioner.provision(input),
            throwsA(isA<SuiteProvisioningConflict>()),
          );
          await db.execute("UPDATE projects SET is_sandbox=false");
          await db.execute(
            "UPDATE tenants SET environments='[\"production\"]'::jsonb",
          );
          await expectLater(
            provisioner.provision(input),
            throwsA(isA<SuiteProvisioningConflict>()),
          );
        },
      );
      test(
        'concurrent retry converges without duplicate native resources',
        () async {
          final input = parse(body());
          final results = await Future.wait(
            List.generate(4, (_) => provisioner.provision(input)),
          );
          expect(results, everyElement(input.receipt));
          expect(await count('tenants'), 1);
          expect(await count('projects'), 1);
          expect(await count('aortem_suite_memberships'), 2);
        },
      );
    },
    skip: port == null
        ? 'Set DCF_SUITE_TEST_PG_PORT to disposable PostgreSQL'
        : false,
  );
}
