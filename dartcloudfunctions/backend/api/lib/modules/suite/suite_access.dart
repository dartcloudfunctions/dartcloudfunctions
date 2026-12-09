import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart';

class SuiteAccessDenied implements Exception {}

class SuiteAccessUnavailable implements Exception {}

class SuiteUserIdentity {
  const SuiteUserIdentity(this.provider, this.subject, this.email);
  final String provider, subject, email;
  String get localSubject =>
      'suite:${sha256.convert(utf8.encode(jsonEncode([provider, subject])))}';
}

typedef SuiteUserVerifier = Future<SuiteUserIdentity> Function(String token);

/// Verifies the suite Firebase project separately from legacy product sign-in.
/// Provider/subject, never an email match, determines the product principal.
SuiteUserVerifier suiteUserVerifier(String projectId) {
  if (!RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(projectId)) {
    throw ArgumentError('Suite Firebase project required');
  }
  final auth = FirebaseAuth(projectId: projectId);
  return (token) async {
    final claims = await auth.verifyIdToken(token);
    final uid = claims['uid'];
    final email = claims['email'];
    final firebase = claims['firebase'];
    if (uid is! String ||
        uid.isEmpty ||
        uid.length > 128 ||
        email is! String ||
        email.trim().isEmpty ||
        claims['email_verified'] != true ||
        firebase is! Map ||
        firebase['tenant'] != null) {
      throw SuiteAccessDenied();
    }
    return SuiteUserIdentity('firebase:$projectId', uid, email);
  };
}

class SuiteProductPrincipal {
  const SuiteProductPrincipal({
    required this.organizationId,
    required this.tenantId,
    required this.subject,
    required this.email,
    required this.role,
    required this.revision,
    required this.applicationId,
    required this.projectId,
  });
  final String organizationId, tenantId, subject, email, role;
  final int revision;
  final String applicationId, projectId;
}

class SuiteLocalBinding {
  const SuiteLocalBinding(this.role, this.applicationId, this.projectId);
  final String role, applicationId, projectId;
}

abstract interface class SuiteLocalAccessStore {
  Future<SuiteLocalBinding?> binding(
    String organization,
    String tenant,
    int revision,
    SuiteUserIdentity user,
  );
}

/// Rechecks the native workspace and immutable setup receipt on every request.
/// Raw UID and email lookups cannot grant suite membership.
class PostgresSuiteLocalAccessStore implements SuiteLocalAccessStore {
  PostgresSuiteLocalAccessStore(this.connect);
  final Future<Connection> Function() connect;

  @override
  Future<SuiteLocalBinding?> binding(
    String organization,
    String tenant,
    int revision,
    SuiteUserIdentity user,
  ) async {
    final db = await connect();
    try {
      final rows = await db.execute(
        Sql.named('''SELECT m.role,
          a.application_id::text,a.project_id
        FROM aortem_suite_tenants s
        JOIN tenants t ON t.id=s.tenant_id
        JOIN aortem_suite_memberships m ON m.organization_id=s.organization_id
        JOIN aortem_suite_applications a ON a.organization_id=s.organization_id
        JOIN projects p ON p.id=a.project_id AND p.tenant_id=s.tenant_id
        WHERE s.organization_id=@org::uuid AND s.tenant_id=@tenant
          AND s.contract_revision=@revision AND s.status='provisioned'
          AND t.is_active AND NOT t.is_sandbox AND NOT p.is_sandbox
          AND t.environments='["development","production"]'::jsonb
          AND t.subscription->>'source'='aortem_suite'
          AND t.subscription->>'plan'='standard'
          AND t.subscription->>'status'='active'
          AND t.primary_email='suite+'||@org::text||'@accounts.invalid'
          AND p.uid=t.owner_id AND p.is_default
          AND a.project_id='suite-'||a.application_id::text
          AND m.auth_provider=@provider AND m.external_subject=@subject
          AND m.local_subject=@local
      '''),
        parameters: {
          'org': organization,
          'tenant': tenant,
          'revision': revision,
          'provider': user.provider,
          'subject': user.subject,
          'local': user.localSubject,
        },
      );
      if (rows.length != 1) return null;
      final row = rows.single;
      return SuiteLocalBinding(
        row[0] as String,
        row[1] as String,
        row[2] as String,
      );
    } finally {
      await db.close();
    }
  }
}

String suiteTenantId(String organization) => 'suite-$organization';

/// Checks the live canonical membership on every request, then product-local
/// membership. Revocation, suspended contracts and unavailable authority fail
/// closed. No token exchange, role headers, email linking or cached grants.
class SuiteAccessResolver {
  SuiteAccessResolver({
    required this.baseUrl,
    required this.verify,
    required this.local,
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 5),
  }) : clientFactory = clientFactory ?? http.Client.new {
    if (baseUrl.scheme != 'https' ||
        baseUrl.host.isEmpty ||
        baseUrl.userInfo.isNotEmpty ||
        baseUrl.hasQuery ||
        baseUrl.hasFragment ||
        (baseUrl.path.isNotEmpty && baseUrl.path != '/') ||
        timeout <= Duration.zero ||
        timeout > const Duration(seconds: 10)) {
      throw ArgumentError(
        'Fixed HTTPS suite authority and bounded deadline required',
      );
    }
  }
  final Uri baseUrl;
  final SuiteUserVerifier verify;
  final SuiteLocalAccessStore local;
  final http.Client Function() clientFactory;
  final Duration timeout;
  static final uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  Future<SuiteProductPrincipal> resolve(
    String token,
    String organization,
  ) async {
    if (!uuid.hasMatch(organization) ||
        token.isEmpty ||
        token.length > 8192 ||
        token.contains(RegExp(r'\s')))
      throw SuiteAccessDenied();
    late SuiteUserIdentity user;
    try {
      user = await verify(token).timeout(timeout);
    } on TimeoutException {
      throw SuiteAccessUnavailable();
    } catch (_) {
      throw SuiteAccessDenied();
    }
    final client = clientFactory();
    try {
      final grant = await _canonical(
        client,
        token,
        organization,
      ).timeout(timeout);
      final tenant = grant['productTenantId'] as String;
      final revision = grant['contractRevision'] as int;
      final binding = await local.binding(organization, tenant, revision, user);
      if (binding == null ||
          !uuid.hasMatch(binding.applicationId) ||
          binding.projectId != 'suite-${binding.applicationId}')
        throw SuiteAccessDenied();
      final localRole = binding.role;
      const permissions = {'viewer': 0, 'admin': 1, 'owner': 2};
      final canonicalRole = grant['organizationRole'];
      final canonicalLevel = permissions[canonicalRole] ?? 0;
      final localLevel = permissions[localRole];
      if (localLevel == null) throw SuiteAccessDenied();
      final level = canonicalLevel < localLevel ? canonicalLevel : localLevel;
      return SuiteProductPrincipal(
        organizationId: organization,
        tenantId: tenant,
        subject: user.localSubject,
        email: user.email,
        role: ['viewer', 'admin', 'owner'][level],
        revision: revision,
        applicationId: binding.applicationId,
        projectId: binding.projectId,
      );
    } on SuiteAccessDenied {
      rethrow;
    } catch (_) {
      throw SuiteAccessUnavailable();
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> _canonical(
    http.Client client,
    String token,
    String organization,
  ) async {
    final request =
        http.Request(
            'GET',
            baseUrl.resolve(
              '/v1/suite/organizations/$organization/products/dartcloudfunctions/access',
            ),
          )
          ..followRedirects = false
          ..headers.addAll({
            'authorization': 'Bearer $token',
            'accept': 'application/json',
          });
    final response = await client.send(request);
    if ([401, 403, 404].contains(response.statusCode)) {
      await response.stream.listen((_) {}).cancel();
      throw SuiteAccessDenied();
    }
    if (response.statusCode != 200 || (response.contentLength ?? 0) > 8192) {
      await response.stream.listen((_) {}).cancel();
      throw SuiteAccessUnavailable();
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > 8192) throw SuiteAccessUnavailable();
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data['organizationId'] != organization ||
        data['productKey'] != 'dartcloudfunctions' ||
        data['runtimeOwner'] != 'dartcloudfunctions' ||
        data['included'] != true ||
        data['bindingAvailable'] != true ||
        data['provisioningStatus'] != 'active' ||
        data['planCode'] != 'aortem_standard' ||
        data['productTenantId'] != suiteTenantId(organization) ||
        data['contractRevision'] is! int ||
        data['contractRevision'] < 1 ||
        ![
          'owner',
          'admin',
          'billing_admin',
          'technical_admin',
          'security_admin',
          'member',
          'viewer',
          'support',
        ].contains(data['organizationRole'])) {
      throw SuiteAccessDenied();
    }
    return data;
  }
}
