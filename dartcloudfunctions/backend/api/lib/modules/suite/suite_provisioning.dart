import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';

class SuiteProvisioningConflict implements Exception {}

/// Input from the authenticated control-plane workload. Browser routes must
/// never instantiate this request from user-supplied organization/role headers.
class SuiteProvisioningRequest {
  SuiteProvisioningRequest._(
    this.organizationId,
    this.revision,
    this.key,
    this.name,
    this.applicationId,
    this.applicationName,
    this.members,
  );
  final String organizationId, key, name, applicationId, applicationName;
  final int revision;
  final List<Map<String, String>> members;
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  factory SuiteProvisioningRequest.parse(
    Object? value, {
    required String provider,
  }) {
    bool exact(Map map, List<String> names) =>
        map.length == names.length && map.keys.every(names.contains);
    bool bounded(Object? text, int max) =>
        text is String &&
        text.isNotEmpty &&
        text.trim() == text &&
        text.length <= max &&
        !RegExp(r'[\x00-\x1f\x7f]').hasMatch(text);
    bool uuid(Object? text) => text is String && _uuid.hasMatch(text);
    Never invalid() =>
        throw const FormatException('Invalid suite provisioning request');
    if (!RegExp(r'^firebase:[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(provider))
      invalid();
    if (value is! Map ||
        !exact(value, [
          'organizationId',
          'product',
          'contractRevision',
          'idempotencyKey',
          'input',
        ]) ||
        !uuid(value['organizationId']) ||
        value['product'] != 'dartcloudfunctions' ||
        value['contractRevision'] is! int ||
        value['contractRevision'] < 1 ||
        value['contractRevision'] > 9007199254740991 ||
        !bounded(value['idempotencyKey'], 200))
      invalid();
    final input = value['input'];
    if (input is! Map ||
        !exact(input, [
          'organizationName',
          'plan',
          'members',
          'applications',
        ]) ||
        input['plan'] != 'aortem_standard' ||
        !bounded(input['organizationName'], 120))
      invalid();
    final apps = input['applications'];
    final users = input['members'];
    if (apps is! List ||
        apps.length != 1 ||
        apps.single is! Map ||
        !exact(apps.single, ['id', 'name']) ||
        !uuid(apps.single['id']) ||
        !bounded(apps.single['name'], 120) ||
        users is! List ||
        users.isEmpty ||
        users.length > 100)
      invalid();
    final members = <Map<String, String>>[];
    final identities = <String>{};
    for (final user in users) {
      if (user is! Map ||
          !exact(user, ['provider', 'subject', 'email', 'role']) ||
          user['provider'] != provider ||
          !bounded(user['subject'], 128) ||
          !bounded(user['email'], 254) ||
          !RegExp(
            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
          ).hasMatch(user['email'] as String) ||
          ![
            'owner',
            'admin',
            'billing_admin',
            'technical_admin',
            'security_admin',
            'member',
            'viewer',
            'support',
          ].contains(user['role']))
        invalid();
      if (!identities.add(user['subject'] as String)) invalid();
      members.add({
        for (final key in ['provider', 'subject', 'email', 'role'])
          key: user[key] as String,
      });
    }
    if (!members.any((user) => user['role'] == 'owner')) invalid();
    members.sort((a, b) => a['subject']!.compareTo(b['subject']!));
    return SuiteProvisioningRequest._(
      value['organizationId'],
      value['contractRevision'],
      value['idempotencyKey'],
      input['organizationName'],
      apps.single['id'],
      apps.single['name'],
      List.unmodifiable(members.map(Map<String, String>.unmodifiable)),
    );
  }

  String get tenantId => 'suite-$organizationId';
  String get projectId => 'suite-$applicationId';
  String localSubject(Map<String, String> member) =>
      'suite:${sha256.convert(utf8.encode(jsonEncode([member['provider'], member['subject']])))}';
  String get fingerprint => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            organizationId,
            revision,
            key,
            name,
            applicationId,
            applicationName,
            for (final member in members)
              [
                member['provider'],
                member['subject'],
                member['email'],
                member['role'],
              ],
          ]),
        ),
      )
      .toString();
  Map<String, Object> get receipt => {
    'organizationId': organizationId,
    'product': 'dartcloudfunctions',
    'contractRevision': revision,
    'idempotencyKey': key,
    'localTenantId': tenantId,
  };
}

/// Creates the product-owned tenant/project/membership mapping in one transaction.
/// It does not link or rewrite legacy users by email, mint sessions, or authorize
/// product use without a fresh canonical membership check at the access boundary.
class PostgresSuiteProvisioner {
  PostgresSuiteProvisioner(this.connect);

  /// Each invocation owns a fresh connection; transaction scopes are not shared
  /// with the server's existing single-connection repositories.
  final Future<Connection> Function() connect;

  Future<Map<String, Object>> provision(
    SuiteProvisioningRequest request,
  ) async {
    final connection = await connect();
    try {
      return await connection.runTx((tx) async {
        await tx.execute("SET LOCAL statement_timeout='4s'");
        await tx.execute("SET LOCAL lock_timeout='2s'");
        await tx.execute(
          Sql.named(
            'SELECT pg_advisory_xact_lock(hashtextextended(@org,72928))',
          ),
          parameters: {'org': request.organizationId},
        );
        // The organization advisory lock serializes setup attempts. These
        // immutable mappings need SELECT/INSERT only; row-locking SELECTs would
        // unnecessarily require UPDATE permission. A receipt grants no user
        // access: the central worker and each product request recheck authority.
        final previous = await tx.execute(
          Sql.named(
            'SELECT * FROM aortem_suite_tenants WHERE organization_id=@org::uuid',
          ),
          parameters: {'org': request.organizationId},
        );
        if (previous.isNotEmpty) {
          final row = previous.single.toColumnMap();
          if (row['status'] != 'provisioned' ||
              row['tenant_id'] != request.tenantId ||
              row['contract_revision'] != request.revision ||
              row['idempotency_key'] != request.key ||
              row['input_sha256'] != request.fingerprint)
            throw SuiteProvisioningConflict();
          final tenant = await tx.execute(
            Sql.named('''SELECT t.is_active FROM tenants t
            JOIN aortem_suite_applications a ON a.organization_id=@org::uuid
            JOIN projects p ON p.id=a.project_id AND p.tenant_id=t.id
            WHERE t.id=@tenant AND NOT t.is_sandbox AND NOT p.is_sandbox
              AND a.application_id=@app::uuid AND a.project_id=@project
              AND t.environments='["development","production"]'::jsonb
              AND t.subscription->>'source'='aortem_suite'
              AND t.subscription->>'plan'='standard'
              AND t.subscription->>'status'='active'
              AND p.uid=t.owner_id AND p.is_default'''),
            parameters: {
              'tenant': request.tenantId,
              'org': request.organizationId,
              'app': request.applicationId,
              'project': request.projectId,
            },
          );
          if (tenant.length != 1 || tenant.single.single != true)
            throw SuiteProvisioningConflict();
          return request.receipt;
        }
        final owner = request.members.firstWhere((m) => m['role'] == 'owner');
        await tx.execute(
          Sql.named('''INSERT INTO tenants
          (id,name,primary_email,owner_id,is_active,is_sandbox,environments,subscription)
          VALUES(@tenant,@name,@email,@owner,true,false,'["development","production"]'::jsonb,
          jsonb_build_object('plan','standard','status','active','billingCycle','monthly',
            'startDate',now(),'source','aortem_suite'))'''),
          parameters: {
            'tenant': request.tenantId,
            'name': request.name,
            'email': 'suite+${request.organizationId}@accounts.invalid',
            'owner': request.localSubject(owner),
          },
        );
        await tx.execute(
          Sql.named('''INSERT INTO aortem_suite_tenants
          (organization_id,tenant_id,contract_revision,idempotency_key,input_sha256,status)
          VALUES(@org::uuid,@tenant,@revision,@key,@hash,'provisioned')'''),
          parameters: {
            'org': request.organizationId,
            'tenant': request.tenantId,
            'revision': request.revision,
            'key': request.key,
            'hash': request.fingerprint,
          },
        );
        // One bounded statement, regardless of membership count. Financial and
        // support roles cannot gain product administration through setup.
        await tx.execute(
          Sql.named('''INSERT INTO aortem_suite_memberships
            (organization_id,auth_provider,external_subject,local_subject,role)
            SELECT @org::uuid,m.provider,m.subject,m.local,m.role
            FROM jsonb_to_recordset(@members::jsonb)
              AS m(provider text,subject text,local text,role text)'''),
          parameters: {
            'org': request.organizationId,
            'members': jsonEncode([
              for (final member in request.members)
                {
                  'provider': member['provider'],
                  'subject': member['subject'],
                  'local': request.localSubject(member),
                  'role': ['owner', 'admin'].contains(member['role'])
                      ? member['role']
                      : 'viewer',
                },
            ]),
          },
        );
        await tx.execute(
          Sql.named(
            '''INSERT INTO projects(id,tenant_id,uid,organization_name,project_name,is_default,is_sandbox)
          VALUES(@project,@tenant,@owner,@organization,@name,true,false)''',
          ),
          parameters: {
            'project': request.projectId,
            'tenant': request.tenantId,
            'name': request.applicationName,
            'organization': request.name,
            'owner': request.localSubject(owner),
          },
        );
        await tx.execute(
          Sql.named(
            '''INSERT INTO aortem_suite_applications(organization_id,application_id,project_id)
          VALUES(@org::uuid,@app::uuid,@project)''',
          ),
          parameters: {
            'org': request.organizationId,
            'app': request.applicationId,
            'project': request.projectId,
          },
        );
        return request.receipt;
      });
    } finally {
      await connection.close();
    }
  }
}
