import 'dart:async';
import 'dart:convert';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:platform_suite_runtime/platform_suite_runtime.dart';
import 'package:shelf/shelf.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_function_store.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_session_handler.dart';

/// Bounded native draft operations. Every request resolves current membership,
/// obtains an allowance, and commits data and accounting in one transaction.
/// This route never deploys code or starts work in a customer's cloud account.
Handler suiteFunctionHandler({
  required ResolveSuitePrincipal? resolve,
  required SuiteResourceExecutor? executor,
}) {
  var busy = false;
  return (request) async {
    if (resolve == null || executor == null) {
      return _error(503, 'SUITE_OPERATIONS_UNAVAILABLE');
    }
    final path = request.requestedUri.path;
    const root = '/api/suite/functions';
    final id = path.startsWith('$root/')
        ? path.substring(root.length + 1)
        : null;
    if (path != root &&
        (id == null || !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id))) {
      return _error(404, 'NOT_FOUND');
    }
    final method = request.method;
    if (!(id == null ? ['GET', 'POST'] : ['GET', 'PUT', 'DELETE']).contains(
      method,
    )) {
      return _error(405, 'METHOD_NOT_ALLOWED');
    }
    final auth = request.headers['authorization'];
    final organization = request.headers['x-aortem-organization'];
    if (auth == null ||
        !auth.startsWith('Bearer ') ||
        auth.length <= 7 ||
        auth.length > 8199 ||
        auth.substring(7).contains(RegExp(r'\s')) ||
        organization == null ||
        !SuiteAccessResolver.uuid.hasMatch(organization)) {
      return _error(401, 'SUITE_IDENTITY_REQUIRED');
    }
    if (busy) return _error(429, 'SUITE_ACCESS_BUSY');
    busy = true;
    try {
      final principal = await resolve(auth.substring(7), organization);
      if (principal.organizationId != organization ||
          principal.tenantId != suiteTenantId(organization) ||
          !SuiteAccessResolver.uuid.hasMatch(principal.applicationId) ||
          principal.projectId != 'suite-${principal.applicationId}' ||
          !['owner', 'admin', 'viewer'].contains(principal.role) ||
          principal.revision < 1 ||
          (request.headers['x-tenant-id'] != null &&
              request.headers['x-tenant-id'] != principal.tenantId) ||
          request.url.queryParametersAll.entries.any(
            (entry) =>
                method != 'GET' ||
                id != null ||
                entry.key != 'after' ||
                entry.value.length != 1 ||
                !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(entry.value.single),
          )) {
        throw SuiteAccessDenied();
      }
      if (method != 'GET' && principal.role == 'viewer')
        throw SuiteAccessDenied();
      final fields = ['POST', 'PUT'].contains(method)
          ? await _fields(request)
          : null;
      return await executor.execute<Response>(
        principal: SuiteResourceScope(
          organizationId: organization,
          tenantId: principal.tenantId,
          revision: principal.revision,
        ),
        customerToken: auth.substring(7),
        operation: method == 'GET' ? 'read' : 'management',
        work: (tx, admission) async {
          final store = SuiteFunctionStore(tx, principal);
          late Response result;
          try {
            if (method == 'GET' && id == null) {
              final rows = await store.listSummaries(
                after: request.url.queryParameters['after'],
              );
              result = _json(200, {
                'functions': rows.take(50).toList(),
                'nextCursor': rows.length > 50 ? rows[49]['id'] : null,
              });
            } else if (method == 'GET') {
              final function = await store.get(id!);
              result = function == null
                  ? _error(404, 'NOT_FOUND')
                  : _json(200, function.toJson());
            } else if (method == 'POST') {
              result = _json(
                201,
                (await store.create(_model(fields!, principal))).toJson(),
              );
            } else if (method == 'PUT') {
              final existing = await store.get(id!);
              result = existing == null
                  ? _error(404, 'NOT_FOUND')
                  : _json(
                      200,
                      (await store.update(
                        _model(fields!, principal, existing: existing),
                      ))!.toJson(),
                    );
            } else {
              result = await store.delete(id!)
                  ? _json(200, {'deleted': true})
                  : _error(404, 'NOT_FOUND');
            }
          } on SuiteFunctionConflict {
            result = _error(409, 'FUNCTION_NOT_EDITABLE');
          } on SuiteAccessDenied {
            result = _error(403, 'SUITE_ACCESS_DENIED');
          }
          final bytes = await result.read().expand((chunk) => chunk).toList();
          if (bytes.length > 1048576) throw _InvalidBody(413);
          final headerBytes = result.headers.entries.fold<int>(
            4096,
            (total, entry) =>
                total +
                utf8.encode(entry.key).length +
                utf8.encode(entry.value).length +
                4,
          );
          return SuiteMeasuredOperation(
            Response(result.statusCode, body: bytes, headers: result.headers),
            bytes.length + headerBytes,
            commitData: result.statusCode < 400,
          );
        },
      );
    } on SuiteAccessDenied {
      return _error(403, 'SUITE_ACCESS_DENIED');
    } on SuiteResourceDenied catch (error) {
      final status = switch (error.code) {
        'RESOURCE_ACCESS_DENIED' || 'OPERATION_UNAVAILABLE' => 403,
        'ATTEMPT_ALREADY_ADMITTED' || 'RESOURCE_REQUEST_CONFLICT' => 409,
        _ => 429,
      };
      return _error(status, error.code);
    } on SuiteResourceBusy {
      return _error(429, 'SUITE_ACCESS_BUSY');
    } on _InvalidBody catch (e) {
      return _error(e.status, 'INVALID_FUNCTION_REQUEST');
    } catch (_) {
      return _error(503, 'SUITE_OPERATIONS_UNAVAILABLE');
    } finally {
      busy = false;
    }
  };
}

Response _json(int status, Object body) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
);
Response _error(int status, String code) => _json(status, {'error': code});

class _InvalidBody implements Exception {
  _InvalidBody(this.status);
  final int status;
}

Future<Map<String, String>> _fields(Request request) async {
  if (request.headers['content-type']?.split(';').first.trim() !=
      'application/json') {
    throw _InvalidBody(415);
  }
  final bytes = <int>[];
  final reader = StreamIterator(request.read());
  final deadline = Stopwatch()..start();
  try {
    while (true) {
      final remaining = const Duration(seconds: 5) - deadline.elapsed;
      if (remaining <= Duration.zero) throw _InvalidBody(408);
      if (!await reader.moveNext().timeout(remaining)) break;
      if (bytes.length + reader.current.length > 1048576)
        throw _InvalidBody(413);
      bytes.addAll(reader.current);
    }
    final value = jsonDecode(utf8.decode(bytes));
    const fields = {
      'name': 128,
      'description': 4096,
      'code_file': 524288,
      'pubspec_yaml': 65536,
      'docker_file': 65536,
      'runtime': 128,
    };
    if (value is! Map<String, dynamic> ||
        value.isEmpty ||
        value.length > fields.length) {
      throw _InvalidBody(400);
    }
    final result = <String, String>{};
    for (final entry in value.entries) {
      if (!fields.containsKey(entry.key) ||
          entry.value is! String ||
          utf8.encode(entry.value as String).length > fields[entry.key]!)
        throw _InvalidBody(400);
      result[entry.key] = entry.value as String;
    }
    if ((request.method == 'POST' && !result.containsKey('name')) ||
        (result.containsKey('name') && result['name']!.trim().isEmpty))
      throw _InvalidBody(400);
    return result;
  } on TimeoutException {
    throw _InvalidBody(408);
  } on FormatException {
    throw _InvalidBody(400);
  } finally {
    await reader.cancel();
  }
}

FunctionModel _model(
  Map<String, String> fields,
  SuiteProductPrincipal principal, {
  FunctionModel? existing,
}) {
  final now = DateTime.now().toUtc();
  return FunctionModel(
    id: existing?.id ?? generateSafeUniqueIdUUID(),
    tenantId: principal.tenantId,
    projectId: principal.projectId,
    name: fields['name']?.trim() ?? existing!.name,
    description: fields['description'] ?? existing?.description ?? '',
    codeFile: fields['code_file'] ?? existing?.codeFile ?? '',
    pubspecYamlFile: fields['pubspec_yaml'] ?? existing?.pubspecYamlFile ?? '',
    dockerFile: fields['docker_file'] ?? existing?.dockerFile ?? '',
    runtime: fields['runtime'] ?? existing?.runtime,
    accessManagement: existing?.accessManagement ?? 'http',
    triggerType: existing?.triggerType,
    lastChangeBy: principal.subject,
    status: 'draft',
    createdAt: existing?.createdAt ?? now,
    updatedAt: now,
  );
}
