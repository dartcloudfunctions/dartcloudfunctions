import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'suite_access.dart';

typedef ResolveSuitePrincipal =
    Future<SuiteProductPrincipal> Function(String token, String organization);

/// Read-only handoff to the already provisioned application. Every request
/// rechecks canonical membership and the native workspace receipt. This does
/// not mint a legacy token or authorize unmetered product operations.
Handler suiteSessionHandler({required ResolveSuitePrincipal? resolve}) {
  var busy = false;
  Response error(int status, String code) => Response(
    status,
    body: jsonEncode({'error': code}),
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );
  return (Request request) async {
    if (resolve == null) return error(503, 'SUITE_ACCESS_UNAVAILABLE');
    if (request.method != 'GET') return error(405, 'METHOD_NOT_ALLOWED');
    final auth = request.headers['authorization'];
    final organization = request.headers['x-aortem-organization'];
    if (auth == null ||
        !auth.startsWith('Bearer ') ||
        auth.length <= 7 ||
        auth.length > 8199 ||
        auth.substring(7).contains(RegExp(r'\s')) ||
        organization == null ||
        !SuiteAccessResolver.uuid.hasMatch(organization)) {
      return error(401, 'SUITE_IDENTITY_REQUIRED');
    }
    if (busy) return error(429, 'SUITE_ACCESS_BUSY');
    busy = true;
    try {
      final principal = await resolve(auth.substring(7), organization);
      if (principal.organizationId != organization ||
          principal.tenantId != suiteTenantId(organization) ||
          !SuiteAccessResolver.uuid.hasMatch(principal.applicationId) ||
          principal.projectId != 'suite-${principal.applicationId}' ||
          !['owner', 'admin', 'viewer'].contains(principal.role) ||
          principal.revision < 1) {
        throw SuiteAccessDenied();
      }
      // Conflicting client context must not silently select another workspace.
      if ((request.headers['x-tenant-id'] != null &&
              request.headers['x-tenant-id'] != principal.tenantId) ||
          (request.url.queryParametersAll['projectId'] ?? []).any(
            (id) => id != principal.projectId,
          )) {
        throw SuiteAccessDenied();
      }
      return Response.ok(
        jsonEncode({
          'organizationId': principal.organizationId,
          'productTenantId': principal.tenantId,
          'productKey': 'dartcloudfunctions',
          'role': principal.role,
          'planCode': 'aortem_standard',
          'contractRevision': principal.revision,
          'workspace': {
            'applicationId': principal.applicationId,
            'projectId': principal.projectId,
            'environments': ['development', 'production'],
          },
        }),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
      );
    } on SuiteAccessDenied {
      return error(403, 'SUITE_ACCESS_DENIED');
    } catch (_) {
      return error(503, 'SUITE_ACCESS_UNAVAILABLE');
    } finally {
      busy = false;
    }
  };
}

/// An explicit suite request cannot fall back to standalone account/billing
/// handlers while the separately metered product-operation path is unavailable.
Handler suiteCustomerBoundary({
  required Handler session,
  required Handler legacy,
  Handler? functions,
}) => (request) {
  if (request.requestedUri.path == '/api/suite/session')
    return session(request);
  if (request.requestedUri.path == '/api/suite/functions' ||
      request.requestedUri.path.startsWith('/api/suite/functions/')) {
    return functions == null
        ? Response(
            503,
            body: jsonEncode({'error': 'SUITE_OPERATIONS_UNAVAILABLE'}),
            headers: {
              'content-type': 'application/json',
              'cache-control': 'no-store',
            },
          )
        : functions(request);
  }
  if (request.headers.containsKey('x-aortem-organization')) {
    return Response(
      503,
      body: jsonEncode({'error': 'SUITE_OPERATIONS_UNAVAILABLE'}),
      headers: {
        'content-type': 'application/json',
        'cache-control': 'no-store',
      },
    );
  }
  return legacy(request);
};
