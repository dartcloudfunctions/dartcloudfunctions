import 'dart:async';
import 'dart:io';
import 'package:dartcloudfunctions_api/modules/suite/suite_access.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_session_handler.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_function_handler.dart';
import 'package:platform_suite_runtime/platform_suite_runtime.dart';
import 'package:postgres/postgres.dart';
import 'package:dartcloudfunctions_api/modules/suite/google_workload_identity.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_provisioning.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_provisioning_handler.dart';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/config/feature_flag_config.dart';
import 'package:dartcloudfunctions_api/config/firebase_initializer.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:dartcloudfunctions_api/middleware/cors_middleware.dart';
import 'package:dartcloudfunctions_api/middleware/error_middleware.dart';
import 'package:dartcloudfunctions_api/middleware/ip_security_middleware.dart';
import 'package:dartcloudfunctions_api/route/public_metadata_routes.dart';
import 'package:dartcloudfunctions_api/route/route.dart'; // Ensure this contains AdminApiRoutes & UserApiRoutes
import 'package:dartcloudfunctions_infra/persistence/ip_security_repository_impl.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

Future<void> main() async {
  _configureLogging();
  final logger = LOGGING.Logger('DartCloudFunctions');

  try {
    // 1. Load Config ONCE
    final _cfg = await AppConfiguration.fromEnvironment();
    logger.info('🚀 Starting DartCloudFunctions server...');

    await FeatureFlagConfig.initialize(
      apiUrl: _cfg.intelliToggleApiUrl,
      clientId: _cfg.intelliToggleClientId,
      clientSecret: _cfg.intelliToggleClientSecret,
      tenantId: _cfg.intelliToggleTenantId,
      projectId: _cfg.intelliToggleProjectId,
      environment: _cfg.intelliToggleEnvironment,
      namespace: 'dartcloudfunctions',
    );

    // 2. Firebase Init
    await FirebaseInitializer.initialize(
      firebaseProjectId: _cfg.firebaseProjectId,
      targetServiceAccountEmail: _cfg.workloadIdentityServiceAccountEmail,
    );
    logger.info('✅ Firebase initialized successfully!');

    // 3. Database Pool Init
    final dbPool = PostgresPool.shared(_cfg);

    try {
      await dbPool.initialize();
      logger.info('✅ Database connected successfully!');
    } on TimeoutException catch (e, stack) {
      logger.severe('❌ Database connection failed (Timeout): $e', e, stack);
      exit(1);
    } catch (e, stack) {
      logger.severe('❌ Database connection failed: $e', e, stack);
      exit(1);
    }

    final ipRepo = PostgresIpSecurityRepository(dbPool);

    // ---------------------------------------------------------
    // 🚦 Public Paths Configuration
    // ---------------------------------------------------------
    // Update these to match the new split router paths
    const publicPaths = [
      'health',
      'webhooks/stripe',
      'v1/webhooks/stripe',
      'auth', // 👈 Admin: /auth (Login/SSO)
      'api/v1/auth', // 👈 User: /api/v1/auth (Login/Register)
      'api/v1/oauth2/token',
      'api/v1/pricing-tiers',
      'api/v1/runtime-versions',
      'api/v1/runtimes',
      'api/v1/invite/validate', // Public: validate invite token (no auth)
      'api/v1/invite/accept', // Public: accept invite (frontend-first auth)
    ];

    // 👇 ADD THIS: Paths that use their OWN auth middleware
    const adminPaths = [
      'api/v1/admin',
      'auth', // 👈 Admin: /auth (Login/SSO)// 👈 All admin routes handle their own auth
    ];

    // ---------------------------------------------------------
    // 🛣️ Router Initialization
    // ---------------------------------------------------------

    // 1. Initialize Admin Router
    final adminRoutes = AdminApiRoutes(dbPool, _cfg);
    final adminRouter = await adminRoutes.router;

    // 2. Initialize User Router
    final userRoutes = UserApiRoutes(dbPool, _cfg);
    final userRouter = await userRoutes.router;
    final adminApiHosts = _loadAdminApiHosts();

    logger.info(
      'Admin API hosts: ${adminApiHosts.map((host) => host.toLowerCase()).join(', ')}',
    );

    // 3. Domain Dispatcher Handler
    // Decides which router to use based on the explicit admin API host list.
    final domainDispatcher = (Request request) {
      if (_shouldUseAdminRouter(request, adminApiHosts)) {
        return adminRouter(request);
      }

      // Default to the user API router
      return userRouter(request);
    };

    // ---------------------------------------------------------
    // 🧱 Middleware Pipeline
    // ---------------------------------------------------------
    final standaloneHandler = Pipeline()
        .addMiddleware(corsMiddleware(_cfg))
        .addMiddleware(logRequests())
        .addMiddleware(checkIpRestrictions(ipRepo))
        .addMiddleware(
          _conditionalAuthMiddleware(publicPaths, adminPaths, dbPool, _cfg),
        )
        .addMiddleware(errorMiddleware())
        .addHandler(
          domainDispatcher,
        ); // 👈 Use the dispatcher instead of a single router

    final suiteEnabled =
        Platform.environment['AORTEM_SUITE_SETUP_ENABLED'] == 'true';
    final suiteIdentity = suiteEnabled
        ? GoogleWorkloadIdentity(
            audience: Platform.environment['AORTEM_SUITE_SETUP_AUDIENCE'] ?? '',
            subject: Platform.environment['AORTEM_SUITE_WORKER_SUBJECT'] ?? '',
            email: Platform.environment['AORTEM_SUITE_WORKER_EMAIL'] ?? '',
          )
        : null;
    final suiteSetup = suiteProvisioningHandler(
      enabled: suiteEnabled,
      provider:
          'firebase:${Platform.environment['AORTEM_SUITE_FIREBASE_PROJECT'] ?? ''}',
      verify: (token) async =>
          suiteIdentity != null && await suiteIdentity.verify(token),
      provision: PostgresSuiteProvisioner(dbPool.openSuiteConnection).provision,
    );
    final suiteAccess =
        Platform.environment['AORTEM_SUITE_ACCESS_ENABLED'] == 'true'
        ? SuiteAccessResolver(
            baseUrl: Uri.parse(
              Platform.environment['AORTEM_SUITE_API_BASE_URL'] ?? '',
            ),
            verify: suiteUserVerifier(
              Platform.environment['AORTEM_SUITE_FIREBASE_PROJECT'] ?? '',
            ),
            local: PostgresSuiteLocalAccessStore(dbPool.openSuiteConnection),
          )
        : null;
    SuiteResourceExecutor? suiteOperations;
    if (suiteAccess != null &&
        Platform.environment['AORTEM_SUITE_OPERATIONS_ENABLED'] == 'true') {
      final authority = Uri.parse(
        Platform.environment['AORTEM_SUITE_RESOURCE_AUTHORITY'] ?? '',
      );
      final identity = SuiteResourceWorkloadIdentity(authority);
      suiteOperations = SuiteResourceExecutor(
        PostgresSuiteResourceJournal(
          dbPool.openSuiteConnection,
          product: SuiteRuntimeProduct.dartcloudfunctions,
          measureStoredBytes: (tx, scope) async =>
              (await tx.execute(
                    Sql.named(
                      'SELECT coalesce(sum(octet_length(to_jsonb(f)::text)),0)::bigint FROM functions f WHERE tenant_id=@tenant',
                    ),
                    parameters: {'tenant': scope.tenantId},
                  )).single.single
                  as int,
        ),
        SuiteResourceClient(
          authority: authority,
          product: SuiteRuntimeProduct.dartcloudfunctions,
          workloadToken: identity.token,
        ),
      );
    }
    final customerHandler = corsMiddleware(_cfg)(
      suiteCustomerBoundary(
        session: suiteSessionHandler(resolve: suiteAccess?.resolve),
        functions: suiteFunctionHandler(
          resolve: suiteAccess?.resolve,
          executor: suiteOperations,
        ),
        legacy: standaloneHandler,
      ),
    );
    // Only the exact setup route uses the verified control-plane workload.
    // Browser and standalone authentication cannot enter this adapter.
    final Handler handler = (request) =>
        request.requestedUri.path == '/internal/aortem-suite/provision'
        ? suiteSetup(request)
        : customerHandler(request);
    final server = await shelf_io.serve(handler, '0.0.0.0', 8080);
    logger.info(
      '✅ Server running at http://${server.address.host}:${server.port}',
    );
  } catch (e, stack) {
    logger.severe('❌ Server failed to start: $e', e, stack);
    rethrow;
  }
}

/// Middleware that checks public paths before enforcing Auth
Middleware _conditionalAuthMiddleware(
  List<String> publicPaths,
  List<String> adminPaths, // 👈 Add this parameter
  PostgresPool pool,
  AppConfiguration config,
) {
  final baseAuth = authenticateFirebaseToken(pool, config);

  return (Handler innerHandler) {
    final authHandler = baseAuth(innerHandler);
    return (Request request) {
      final path = request.url.path;
      final isPublicAzureWifTemplateRequest = shouldBypassFirebaseAuth(request);
      final isPublicMetadataRequest = isPublicMetadataPath(path);

      // Check if the path matches any public paths
      final isPublic = publicPaths.any(
        (publicPath) => path == publicPath || path.startsWith('$publicPath/'),
      );

      // 👇 ADD THIS: Check if it's an admin path (handles its own auth)
      final isAdminPath = adminPaths.any(
        (adminPath) => path == adminPath || path.startsWith('$adminPath/'),
      );

      // Skip user auth for public paths, admin paths, or the Azure Portal
      // bootstrap template fetch, which is protected by a per-register token.
      if (isPublic ||
          isAdminPath ||
          isPublicAzureWifTemplateRequest ||
          isPublicMetadataRequest) {
        return innerHandler(request);
      }

      // Apply user auth for all other paths
      return authHandler(request);
    };
  };
}

void _configureLogging() {
  LOGGING.hierarchicalLoggingEnabled = true;
  LOGGING.Logger.root.level = LOGGING.Level.INFO;
  LOGGING.Logger.root.onRecord.listen((record) {
    final timestamp = record.time.toIso8601String();
    final level = record.level.name;
    final loggerName = record.loggerName;
    final message = record.message;
    print('$timestamp [$level] [$loggerName] $message');
    if (record.error != null) print('  Error: ${record.error}');
    if (record.stackTrace != null) print('  StackTrace: ${record.stackTrace}');
  });
}

Set<String> _loadAdminApiHosts() {
  final rawHosts = Platform.environment['ADMIN_API_HOSTS'] ?? '';
  final configuredHosts = rawHosts
      .split(',')
      .map((host) => _normalizeHost(host.trim()))
      .where((host) => host.isNotEmpty)
      .toSet();

  if (configuredHosts.isEmpty) {
    throw StateError(
      'Missing required ADMIN_API_HOSTS environment variable. '
      'Set it to a comma-separated list of admin API hostnames for this environment.',
    );
  }

  return configuredHosts;
}

bool _shouldUseAdminRouter(Request request, Set<String> adminApiHosts) {
  final normalizedHost = _extractNormalizedHost(request);
  final path = request.url.path;

  if (adminApiHosts.contains(normalizedHost)) {
    return true;
  }

  // Support local development without requiring a dedicated admin hostname.
  return _isLoopbackHost(normalizedHost) && _isAdminPath(path);
}

String _extractNormalizedHost(Request request) {
  final forwardedHost = request.headers['x-forwarded-host'];
  final requestHost = request.headers['host'];
  final rawHost = (forwardedHost ?? requestHost ?? '').split(',').first.trim();

  return _normalizeHost(rawHost);
}

String _normalizeHost(String host) {
  if (host.isEmpty) {
    return '';
  }

  final lowerHost = host.toLowerCase();

  if (lowerHost.startsWith('[')) {
    final closingIndex = lowerHost.indexOf(']');
    if (closingIndex != -1) {
      return lowerHost.substring(0, closingIndex + 1);
    }
  }

  return lowerHost.contains(':') ? lowerHost.split(':').first : lowerHost;
}

bool _isLoopbackHost(String host) => host == 'localhost' || host == '127.0.0.1';

bool _isAdminPath(String path) {
  return path == 'auth' ||
      path.startsWith('auth/') ||
      path == 'api/v1/admin' ||
      path.startsWith('api/v1/admin/');
}
