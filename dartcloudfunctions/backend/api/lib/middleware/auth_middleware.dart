import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/azure_wif_template_request.dart';
import 'package:dartcloudfunctions_api/modules/auth/auth_service.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_jwt.dart';
import 'package:dartcloudfunctions_api/modules/oauth2/oauth2_service.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';

Middleware authenticateFirebaseToken(
  PostgresPool pool,
  AppConfiguration config,
) {
  late final authService = AuthService(Future.value(config), pool);
  late final firebaseAuth = FirebaseApp.instance.getAuth();
  late final oauth2Service = OAuth2Service(
    store: PostgresOAuth2ClientStore(pool),
    jwtCodec: OAuth2JwtCodec(
      secret: config.oauth2JwtSecret,
      issuer: config.publicApiBaseUrl,
    ),
    environment: config.environment,
  );

  return (Handler innerHandler) {
    return (Request request) async {
      if (shouldBypassFirebaseAuth(request)) {
        return innerHandler(request);
      }

      final authHeader =
          request.headers['authorization'] ?? request.headers['Authorization'];

      if (authHeader == null || authHeader.trim().isEmpty) {
        return Response.unauthorized(
          jsonEncode({'error': 'Missing Authorization header'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final normalizedAuthHeader = authHeader.trim();
      final bearerMatch = RegExp(
        r'^Bearer\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(normalizedAuthHeader);

      final token = _normalizeFirebaseToken(
        bearerMatch?.group(1) ?? normalizedAuthHeader,
      );
      if (token.isEmpty || token.split('.').length != 3) {
        return Response.unauthorized(
          jsonEncode({'error': 'Invalid Authorization token format'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      late final Map<String, dynamic> decodedToken;
      late final String uid;

      try {
        decodedToken = await firebaseAuth.verifyIdToken(token);
        final uidValue =
            decodedToken['uid']?.toString() ??
            decodedToken['user_id']?.toString() ??
            decodedToken['sub']?.toString();

        if (uidValue == null || uidValue.isEmpty) {
          throw Exception('Missing uid/user_id/sub in decoded Firebase token');
        }

        uid = uidValue;
      } catch (e, stackTrace) {
        final oauth2Response = await _tryOAuth2Authentication(
          request: request,
          token: token,
          oauth2Service: oauth2Service,
          innerHandler: innerHandler,
        );
        if (oauth2Response != null) {
          return oauth2Response;
        }

        print('AUTH TOKEN VERIFICATION ERROR: $e');
        print('Stack trace: $stackTrace');

        return Response.unauthorized(
          jsonEncode({
            'error': 'Invalid or expired Firebase ID token',
            'details': e.toString(),
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      try {
        final providerId = extractSignInProvider(decodedToken);
        final preferredTenantId =
            request.headers['x-tenant-id'] ?? request.headers['X-Tenant-ID'];
        final resolvedEmail = await authService.resolveVerifiedEmail(
          uid,
          decodedToken,
          allowSyntheticEmail: true,
          allowExternalLookup: true,
        );
        if (resolvedEmail == null) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Email required',
              'code': 'CANONICAL_EMAIL_REQUIRED',
              'message':
                  'A canonical email address is required for sign-in and billing.',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        String? name = decodedToken['name'] as String?;
        name ??= decodedToken['displayName'] as String?;
        name ??= resolvedEmail.split('@').first;

        final userData = await authService.ensureUserTenant(
          uid,
          userEmail: resolvedEmail,
          name: name,
        );
        final tenantAccess = await authService.resolveTenantAccess(
          uid,
          preferredTenantId: preferredTenantId,
        );
        final canonicalEmail = authService.canonicalEmailFromUserData(
          userData,
          fallbackEmail: resolvedEmail,
        );
        if (canonicalEmail == null) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Email required',
              'message':
                  'A canonical email address is required for sign-in and billing.',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        final activeTenantId = tenantAccess['tenant_id']?.toString();
        final activeRole = tenantAccess['role']?.toString();
        final memberships =
            tenantAccess['memberships'] as List<Map<String, dynamic>>? ??
            const [];

        final subscription = await authService.getTenantSubscription(
          uid,
          tenantId: activeTenantId,
        );

        _logDeviceInBackground(request, uid, pool);

        final userContext = {
          ...decodedToken,
          'uid': uid,
          'user_id': decodedToken['user_id']?.toString() ?? uid,
          'sub': decodedToken['sub']?.toString() ?? uid,
          'email': canonicalEmail,
          'tenant_id': activeTenantId,
          'canonical_tenant_id': tenantAccess['canonical_tenant_id']
              ?.toString(),
          'subscription': subscription,
          'displayName': name,
          'has_tenant': activeTenantId != null && activeTenantId.isNotEmpty,
          'provider': providerId,
          'role': activeRole,
          'memberships': memberships,
        };

        final updatedRequest = request.change(
          context: {...request.context, 'uid': uid, 'user': userContext},
        );

        return await innerHandler(updatedRequest);
      } catch (e, stackTrace) {
        print('AUTH USER BOOTSTRAP ERROR: $e');
        print('Stack trace: $stackTrace');

        if (_isForbiddenBootstrapError(e)) {
          return Response.forbidden(
            jsonEncode({
              'error': 'Access denied',
              'code': 'ACCOUNT_INACTIVE',
              'details': e.toString(),
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        return Response.internalServerError(
          body: jsonEncode(buildUserBootstrapErrorPayload(e)),
          headers: {'Content-Type': 'application/json'},
        );
      }
    };
  };
}

bool shouldBypassFirebaseAuth(Request request) {
  return isAzurePublicTemplateRequest(request, allowOptions: true) ||
      _isPublicAuthBootstrapRequest(request);
}

bool _isPublicAuthBootstrapRequest(Request request) {
  final path = request.url.path.replaceFirst(RegExp(r'^/+'), '');
  const publicAuthPaths = {
    'api/v1/auth/signup',
    'api/v1/auth/login',
    'api/v1/auth/signin/google',
    'api/v1/auth/signin/microsoft',
    'api/v1/auth/signin/github',
    'api/v1/auth/forgot-password',
    'api/v1/oauth2/token',
    'auth/signup',
    'auth/login',
    'auth/signin/google',
    'auth/signin/microsoft',
    'auth/signin/github',
    'auth/forgot-password',
    'signup',
    'login',
    'signin/google',
    'signin/microsoft',
    'signin/github',
    'forgot-password',
  };

  return publicAuthPaths.contains(path);
}

Future<Response?> _tryOAuth2Authentication({
  required Request request,
  required String token,
  required OAuth2Service oauth2Service,
  required Handler innerHandler,
}) async {
  final requiredScope = requiredOAuth2ScopeForRequest(request);
  if (_isOAuth2ManagementPath(request)) {
    return _jsonAuthResponse(403, {
      'error': 'forbidden',
      'message': 'OAuth2 client management requires a Firebase user session.',
    });
  }
  if (requiredScope == null) {
    return null;
  }

  try {
    final claims = await oauth2Service.verifyRequestToken(token);
    if (!claims.hasScope(requiredScope)) {
      return _jsonAuthResponse(403, {
        'error': 'insufficient_scope',
        'message': 'OAuth2 token requires the $requiredScope scope.',
        'required_scope': requiredScope,
        'scope': claims.scopes.join(' '),
      });
    }

    final userContext = <String, dynamic>{
      ...claims.payload,
      'uid': claims.clientId,
      'user_id': claims.clientId,
      'sub': claims.clientId,
      'tenant_id': claims.tenantId,
      'canonical_tenant_id': claims.tenantId,
      'project_id': claims.projectId,
      'environment': claims.environment,
      'auth_type': 'oauth2',
      'oauth2_scopes': claims.scopes,
      'subscription': null,
      'has_tenant': true,
      'provider': 'oauth2_client_credentials',
      'role': 'machine',
      'memberships': const <Map<String, dynamic>>[],
    };

    final updatedRequest = request.change(
      context: {
        ...request.context,
        'uid': claims.clientId,
        'user': userContext,
      },
    );
    return await innerHandler(updatedRequest);
  } on OAuth2JwtException catch (error) {
    return _jsonAuthResponse(401, {
      'error': 'invalid_token',
      'message': error.message,
    });
  }
}

String? requiredOAuth2ScopeForRequest(Request request) {
  final path = _normalizedPath(request);
  final method = request.method.toUpperCase();
  final readMethod = method == 'GET' || method == 'HEAD' || method == 'OPTIONS';

  if (_matchesPath(path, 'api/v1/functions/upload') ||
      _matchesPath(path, 'functions/upload') ||
      _matchesPath(path, 'upload')) {
    return 'uploads:write';
  }

  if (_matchesPath(path, 'api/v1/deploy/status') ||
      _matchesPath(path, 'deploy/status')) {
    return 'deployments:read';
  }

  if (_containsSegment(path, 'deployments') ||
      _matchesPath(path, 'api/v1/deploy') ||
      _matchesPath(path, 'deploy')) {
    return readMethod ? 'deployments:read' : 'deployments:write';
  }

  if (_containsSegment(path, 'integrations')) {
    return readMethod ? 'integrations:read' : 'integrations:write';
  }

  if (_isProjectPath(path)) {
    return readMethod ? 'projects:read' : 'projects:write';
  }

  if (_isFunctionPath(path)) {
    return readMethod ? 'functions:read' : 'functions:write';
  }

  return null;
}

bool _isProjectPath(String path) {
  return _matchesAnyPath(path, const [
    'api/v1/projects',
    'api/v1/create-projects',
    'api/v1/delete-project',
    'api/v1/projects-list',
    'api/v1/projects-count',
    'api/v1/projects-usage',
    'api/v1/default-project',
    'api/v1/set-default-project',
    'projects',
    'create-projects',
    'delete-project',
    'projects-list',
    'projects-count',
    'projects-usage',
    'default-project',
    'set-default-project',
  ]);
}

bool _isFunctionPath(String path) {
  return _matchesAnyPath(path, const [
    'api/v1/functions',
    'functions',
    'trigger-types',
    'summary',
    'list-by-status',
    'tenant',
    'usage',
    'get-file',
  ]);
}

bool _isOAuth2ManagementPath(Request request) {
  final path = _normalizedPath(request);
  return _matchesPath(path, 'api/v1/oauth2/clients') ||
      _matchesPath(path, 'oauth2/clients');
}

String _normalizedPath(Request request) =>
    request.url.path.replaceFirst(RegExp(r'^/+'), '').toLowerCase();

bool _matchesAnyPath(String path, Iterable<String> prefixes) =>
    prefixes.any((prefix) => _matchesPath(path, prefix));

bool _matchesPath(String path, String prefix) {
  final normalizedPrefix = prefix.toLowerCase().replaceFirst(
    RegExp(r'^/+'),
    '',
  );
  return path == normalizedPrefix || path.startsWith('$normalizedPrefix/');
}

bool _containsSegment(String path, String segment) =>
    path.split('/').contains(segment.toLowerCase());

Response _jsonAuthResponse(int status, Map<String, dynamic> body) => Response(
  status,
  body: jsonEncode(body),
  headers: {'Content-Type': 'application/json'},
);

String _normalizeFirebaseToken(String rawToken) {
  var token = rawToken.trim();

  // Apidog/manual testing sometimes pastes a JSON-stringified token value.
  if (token.length >= 2) {
    final startsWithQuote = token.startsWith('"') || token.startsWith("'");
    final endsWithQuote = token.endsWith('"') || token.endsWith("'");
    if (startsWithQuote && endsWithQuote) {
      token = token.substring(1, token.length - 1).trim();
    }
  }

  return token;
}

Map<String, dynamic> buildUserBootstrapErrorPayload(Object error) {
  return {
    'error': 'User bootstrap failed',
    'code': 'USER_BOOTSTRAP_FAILED',
    'details': error.toString(),
  };
}

bool _isForbiddenBootstrapError(Object error) {
  final message = error.toString().toLowerCase();
  return message.contains('account deactivated');
}

void _logDeviceInBackground(
  Request request,
  String uid,
  PostgresPool pool,
) async {
  try {
    final clientDeviceId = request.headers['x-client-device-id'];
    final deviceName = request.headers['x-device-name'] ?? 'Unknown Device';
    final deviceType = request.headers['x-device-type'] ?? 'unknown';

    if (clientDeviceId == null || clientDeviceId.isEmpty) {
      return;
    }

    final connectionInfo = request.context['shelf.io.connection_info'];
    String ipAddress = 'unknown';

    if (connectionInfo is HttpConnectionInfo) {
      ipAddress = connectionInfo.remoteAddress.address;
    }

    final connection = await pool.getUserConnection();

    await connection.execute(
      Sql.named('''
        INSERT INTO connected_devices
          (user_id, client_device_id, device_name, device_type, ip_address, location, last_active, is_current_session)
        VALUES
          (@uid, @did, @name, @type, @ip, 'Unknown', NOW(), true)
        ON CONFLICT (user_id, client_device_id)
        DO UPDATE SET
          last_active = NOW(),
          ip_address = EXCLUDED.ip_address,
          device_name = EXCLUDED.device_name,
          is_current_session = true
      '''),
      parameters: {
        'uid': uid,
        'did': clientDeviceId,
        'name': deviceName,
        'type': deviceType,
        'ip': ipAddress,
      },
    );
  } catch (e, stackTrace) {
    print('Background Device Log Failed: $e');
    print('Stack trace: $stackTrace');
  }
}
