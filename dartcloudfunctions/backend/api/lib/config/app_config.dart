import 'dart:convert';
import 'dart:io';

import 'package:googleapis/secretmanager/v1.dart';
import 'package:googleapis_auth/auth_io.dart';

class AppConfiguration {
  final String dbProxyHost;
  final int dbProxyPort;
  final String dbUsername;
  final int dbPoolMaxConnections;
  final Duration dbPoolIdleTimeout;
  final Duration dbPoolMaxLifetime;

  final String firebaseProjectId;
  final String firebaseWebApiKey;
  final String projectId;
  final String environment;

  final String stripeSecretKey;
  final String stripePublishableKey;
  final String stripeWebhookSecret;
  final String stripePriceStandardAnnual;
  final String stripePriceEnhancedAnnual;
  final String stripePriceEnterpriseAnnual;
  final String oauth2JwtSecret;
  final String intelliToggleApiUrl;
  final String intelliToggleClientId;
  final String intelliToggleClientSecret;
  final String intelliToggleAdminClientId;
  final String intelliToggleAdminClientSecret;
  final String intelliToggleTenantId;
  final String intelliToggleProjectId;
  final String intelliToggleEnvironment;
  final String enterpriseSubmissionApiKey;
  final String enterpriseSubmissionRecipient;
  final String controlPlaneApiBaseUrl;
  final String controlPlaneProductLeadApiKey;
  final String avatarBucketName;
  final String? publicApiBaseUrlOverride;
  final String? workloadIdentityServiceAccountEmailOverride;

  static AppConfiguration? _instance;
  static SecretManagerApi? _secretManager;
  static AuthClient? _authClient;

  AppConfiguration._({
    required this.dbProxyHost,
    required this.dbProxyPort,
    required this.dbUsername,
    required this.dbPoolMaxConnections,
    required this.dbPoolIdleTimeout,
    required this.dbPoolMaxLifetime,
    required this.firebaseProjectId,
    required this.firebaseWebApiKey,
    required this.projectId,
    required this.environment,
    required this.stripeSecretKey,
    required this.stripePublishableKey,
    required this.stripeWebhookSecret,
    required this.stripePriceStandardAnnual,
    required this.stripePriceEnhancedAnnual,
    required this.stripePriceEnterpriseAnnual,
    required this.oauth2JwtSecret,
    required this.intelliToggleApiUrl,
    required this.intelliToggleClientId,
    required this.intelliToggleClientSecret,
    required this.intelliToggleAdminClientId,
    required this.intelliToggleAdminClientSecret,
    required this.intelliToggleTenantId,
    required this.intelliToggleProjectId,
    required this.intelliToggleEnvironment,
    required this.enterpriseSubmissionApiKey,
    required this.enterpriseSubmissionRecipient,
    required this.controlPlaneApiBaseUrl,
    required this.controlPlaneProductLeadApiKey,
    required this.avatarBucketName,
    this.publicApiBaseUrlOverride,
    this.workloadIdentityServiceAccountEmailOverride,
  });

  factory AppConfiguration.forTesting({
    String dbProxyHost = '127.0.0.1',
    int dbProxyPort = 5432,
    String dbUsername = 'postgres',
    int? dbPoolMaxConnections,
    Duration? dbPoolIdleTimeout,
    Duration? dbPoolMaxLifetime,
    String firebaseProjectId = 'dartcloudfunctions-prod',
    String firebaseWebApiKey = 'firebase-web-api-key',
    String projectId = 'dartcloudfunctions-prod',
    String environment = 'development',
    String stripeSecretKey = 'stripe-secret-key',
    String stripePublishableKey = 'stripe-publishable-key',
    String stripeWebhookSecret = 'stripe-webhook-secret',
    String stripePriceStandardAnnual = 'price_standard_annual',
    String stripePriceEnhancedAnnual = 'price_enhanced_annual',
    String stripePriceEnterpriseAnnual = 'price_enterprise_annual',
    String oauth2JwtSecret = 'oauth2-jwt-secret',
    String intelliToggleApiUrl = 'https://api.intellitoggle.com',
    String intelliToggleClientId = 'intellitoggle-client-id',
    String intelliToggleClientSecret = 'intellitoggle-client-secret',
    String intelliToggleAdminClientId = 'intellitoggle-admin-client-id',
    String intelliToggleAdminClientSecret = 'intellitoggle-admin-client-secret',
    String intelliToggleTenantId = 'intellitoggle-tenant-id',
    String intelliToggleProjectId = 'intellitoggle-project-id',
    String? intelliToggleEnvironment,
    String enterpriseSubmissionApiKey = 'enterprise-submission-api-key',
    String enterpriseSubmissionRecipient = 'ops@example.com',
    String controlPlaneApiBaseUrl = '',
    String controlPlaneProductLeadApiKey = '',
    String avatarBucketName = 'test-avatar-bucket',
    String publicApiBaseUrl = 'https://api.example.test',
    String workloadIdentityServiceAccountEmail =
        'test-fcm-sender@example.iam.gserviceaccount.com',
  }) {
    _validateProxyConfiguration(
      dbProxyHost: dbProxyHost,
      dbProxyPort: dbProxyPort,
    );

    return AppConfiguration._(
      dbProxyHost: dbProxyHost,
      dbProxyPort: dbProxyPort,
      dbUsername: dbUsername,
      dbPoolMaxConnections:
          dbPoolMaxConnections ?? _defaultDbPoolMaxConnections(environment),
      dbPoolIdleTimeout: dbPoolIdleTimeout ?? const Duration(seconds: 60),
      dbPoolMaxLifetime:
          dbPoolMaxLifetime ??
          (_isProductionEnvironment(environment)
              ? const Duration(minutes: 30)
              : const Duration(minutes: 10)),
      firebaseProjectId: firebaseProjectId,
      firebaseWebApiKey: firebaseWebApiKey,
      projectId: projectId,
      environment: environment,
      stripeSecretKey: stripeSecretKey,
      stripePublishableKey: stripePublishableKey,
      stripeWebhookSecret: stripeWebhookSecret,
      stripePriceStandardAnnual: stripePriceStandardAnnual,
      stripePriceEnhancedAnnual: stripePriceEnhancedAnnual,
      stripePriceEnterpriseAnnual: stripePriceEnterpriseAnnual,
      oauth2JwtSecret: oauth2JwtSecret,
      intelliToggleApiUrl: intelliToggleApiUrl,
      intelliToggleClientId: intelliToggleClientId,
      intelliToggleClientSecret: intelliToggleClientSecret,
      intelliToggleAdminClientId: intelliToggleAdminClientId,
      intelliToggleAdminClientSecret: intelliToggleAdminClientSecret,
      intelliToggleTenantId: intelliToggleTenantId,
      intelliToggleProjectId: intelliToggleProjectId,
      intelliToggleEnvironment: intelliToggleEnvironment ?? environment,
      enterpriseSubmissionApiKey: enterpriseSubmissionApiKey,
      enterpriseSubmissionRecipient: enterpriseSubmissionRecipient,
      controlPlaneApiBaseUrl: controlPlaneApiBaseUrl,
      controlPlaneProductLeadApiKey: controlPlaneProductLeadApiKey,
      avatarBucketName: avatarBucketName,
      publicApiBaseUrlOverride: publicApiBaseUrl,
      workloadIdentityServiceAccountEmailOverride:
          workloadIdentityServiceAccountEmail,
    );
  }

  bool get useCloudSqlProxy => true;

  String get webhookBaseUrl => _requiredNormalizedUrl(const [
    'DCF_PUBLIC_API_BASE_URL',
    'WEBHOOK_BASE_URL',
    'PUBLIC_API_BASE_URL',
    'API_BASE_URL',
  ], description: 'public backend API base URL / webhook base URL');

  String get publicAppBaseUrl => _normalizedUrl(
    Platform.environment['PUBLIC_APP_BASE_URL'] ??
        Platform.environment['APP_BASE_URL'],
  );

  String get publicApiBaseUrl {
    final override = _normalizedUrl(publicApiBaseUrlOverride);
    if (override.isNotEmpty) {
      return override;
    }

    return _requiredNormalizedUrl(const [
      'DCF_PUBLIC_API_BASE_URL',
      'PUBLIC_API_BASE_URL',
      'API_BASE_URL',
    ], description: 'public backend API base URL');
  }

  String get adminAppBaseUrl =>
      _normalizedUrl(Platform.environment['ADMIN_APP_BASE_URL']);

  String get adminApiBaseUrl => _requiredNormalizedUrl(const [
    'ADMIN_API_BASE_URL',
  ], description: 'admin backend API base URL');

  String get opsAppBaseUrl =>
      _normalizedUrl(Platform.environment['OPS_APP_BASE_URL']);

  String get requiredPublicAppBaseUrl => _requiredNormalizedUrl(const [
    'PUBLIC_APP_BASE_URL',
    'APP_BASE_URL',
  ], description: 'public frontend origin');

  List<String> get corsAllowedOrigins {
    final origins = <String>{
      publicAppBaseUrl,
      publicApiBaseUrl,
      adminAppBaseUrl,
      adminApiBaseUrl,
      opsAppBaseUrl,
      ..._parseCsvList(Platform.environment['CORS_ALLOWED_ORIGINS']),
      ..._firebaseHostingOrigins(
        Platform.environment['FIREBASE_HOSTING_SITE']?.trim(),
      ),
      ..._firebaseHostingOrigins(
        Platform.environment['FIREBASE_ADMIN_HOSTING_SITE']?.trim(),
      ),
      'http://localhost',
      'http://localhost:3000',
      'http://localhost:5000',
      'http://localhost:5173',
      'http://localhost:8080',
      'http://127.0.0.1:5000',
      'http://127.0.0.1:5173',
      'http://127.0.0.1:8080',
    };

    return origins.where((origin) => origin.isNotEmpty).toList()..sort();
  }

  String get workloadIdentityServiceAccountEmail {
    final override = workloadIdentityServiceAccountEmailOverride?.trim();
    if (_isUsableValue(override)) {
      return override!;
    }

    final explicit = Platform
        .environment['WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL']
        ?.trim();
    if (_isUsableValue(explicit)) {
      return explicit!;
    }

    throw StateError(
      'WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL is required for Firebase '
      'server-credential initialization.',
    );
  }

  static bool get _isLocalMode =>
      Platform.environment['DCF_LOCAL_MODE']?.trim().toLowerCase() == 'true';

  static void _assertLocalModeIsSafe() {
    final env = Platform.environment;
    final looksDeployed =
        _isProductionEnvironment(env['ENVIRONMENT'] ?? '') ||
        _isProductionEnvironment(env['DCF_ENVIRONMENT'] ?? '') ||
        env.containsKey('KUBERNETES_SERVICE_HOST');
    if (looksDeployed) {
      throw StateError(
        'DCF_LOCAL_MODE must not be enabled in a deployed environment.',
      );
    }
  }

  static Future<AppConfiguration> fromEnvironment({
    bool billingEnabled = false,
  }) async {
    if (_instance != null) {
      return _instance!;
    }
    final localMode = _isLocalMode;
    if (localMode) {
      _assertLocalModeIsSafe();
      print('Local mode: skipping Secret Manager');
    }
    if (!localMode && _secretManager == null) {
      try {
        _authClient = await clientViaApplicationDefaultCredentials(
          scopes: [SecretManagerApi.cloudPlatformScope],
        );
        _secretManager = SecretManagerApi(_authClient!);
        print('Secret Manager initialized');
      } catch (e) {
        final env = Platform.environment;
        final isGKE = env.containsKey('KUBERNETES_SERVICE_HOST');
        final hasWorkloadIdentity = env.containsKey(
          'GOOGLE_SERVICE_ACCOUNT_NAME',
        );
        print('Failed to init Secret Manager:');
        print('   Error: $e');
        print(
          '   Environment: GKE=$isGKE, WorkloadIdentity=$hasWorkloadIdentity',
        );
        print(
          '   Available env vars: ${env.keys.where((k) => k.startsWith('GOOGLE')).toList()}',
        );
        rethrow;
      }
    }

    final bootstrapProjectId = await _resolveBootstrapProjectId();

    final resolvedEnvironment =
        Platform.environment['ENVIRONMENT']?.trim().toLowerCase() ??
        Platform.environment['DCF_ENVIRONMENT']?.trim().toLowerCase() ??
        'development';

    try {
      Future<String> billingValue(String name) => billingEnabled
          ? _getConfigValue(name, bootstrapProjectId)
          : Future.value('');
      final values = await Future.wait([
        _getConfigValue('DB_PROXY_HOST', bootstrapProjectId),
        _getConfigValue(
          'DB_PROXY_PORT',
          bootstrapProjectId,
          defaultValue: '5432',
        ),
        _getConfigValue('DB_USERNAME', bootstrapProjectId),
        _getConfigValue(
          'FIREBASE_PROJECT_ID',
          bootstrapProjectId,
          defaultValue: bootstrapProjectId,
        ),
        _getConfigValue('FIREBASE_WEB_API_KEY', bootstrapProjectId),
        _getConfigValue('PROJECT_ID', bootstrapProjectId),
        billingValue('STRIPE_SECRET_KEY'),
        billingValue('STRIPE_PUBLISHABLE_KEY'),
        billingValue('STRIPE_WEBHOOK_SECRET'),
        billingValue('STRIPE_PRICE_STANDARD_ANNUAL'),
        billingValue('STRIPE_PRICE_ENHANCED_ANNUAL'),
        billingValue('STRIPE_PRICE_ENTERPRISE_ANNUAL'),
        _getConfigValue('OAUTH2_JWT_SECRET', bootstrapProjectId),
        _getConfigValue(
          'INTELLITOGGLE_API_URL',
          bootstrapProjectId,
          defaultValue: 'https://api.intellitoggle.com',
        ),
        _getConfigValue('INTELLITOGGLE_CLIENT_ID', bootstrapProjectId),
        _getConfigValue('INTELLITOGGLE_CLIENT_SECRET', bootstrapProjectId),
        _getConfigValue(
          'INTELLITOGGLE_ADMIN_CLIENT_ID',
          bootstrapProjectId,
          defaultValue: '',
          allowEmpty: true,
        ),
        _getConfigValue(
          'INTELLITOGGLE_ADMIN_CLIENT_SECRET',
          bootstrapProjectId,
          defaultValue: '',
          allowEmpty: true,
        ),
        _getConfigValue('INTELLITOGGLE_TENANT_ID', bootstrapProjectId),
        _getConfigValue(
          'INTELLITOGGLE_PROJECT_ID',
          bootstrapProjectId,
          defaultValue: '',
          allowEmpty: true,
        ),
        _getConfigValue(
          'INTELLITOGGLE_ENVIRONMENT',
          bootstrapProjectId,
          defaultValue: resolvedEnvironment,
        ),
        _getConfigValue('ENTERPRISE_SUBMISSION_FORM', bootstrapProjectId),
        _getConfigValue('ENTERPRISE_SUBMISSION_RECIPIENT', bootstrapProjectId),
        _getConfigValue(
          'CONTROL_PLANE_API_BASE_URL',
          bootstrapProjectId,
          defaultValue: '',
          allowEmpty: true,
        ),
        _getConfigValue(
          'CONTROL_PLANE_PRODUCT_LEAD_API_KEY',
          bootstrapProjectId,
          defaultValue: '',
          allowEmpty: true,
        ),
        _getConfigValue('AVATAR_BUCKET_NAME', bootstrapProjectId),
      ]);

      final dbProxyHost = values[0];
      final dbProxyPort = int.parse(values[1]);
      _validateProxyConfiguration(
        dbProxyHost: dbProxyHost,
        dbProxyPort: dbProxyPort,
      );
      final dbPoolMaxConnections = _getPositiveIntFromEnvironment(
        'DB_POOL_MAX_CONNECTIONS',
        defaultValue: _defaultDbPoolMaxConnections(resolvedEnvironment),
      );
      final dbPoolIdleTimeout = _getPositiveDurationFromEnvironment(
        'DB_POOL_IDLE_TIMEOUT_SECONDS',
        defaultValue: const Duration(seconds: 60),
      );
      final dbPoolMaxLifetime = _getPositiveDurationFromEnvironment(
        'DB_POOL_MAX_LIFETIME_SECONDS',
        defaultValue: _isProductionEnvironment(resolvedEnvironment)
            ? const Duration(minutes: 30)
            : const Duration(minutes: 10),
      );

      _instance = AppConfiguration._(
        dbProxyHost: dbProxyHost,
        dbProxyPort: dbProxyPort,
        dbUsername: values[2],
        dbPoolMaxConnections: dbPoolMaxConnections,
        dbPoolIdleTimeout: dbPoolIdleTimeout,
        dbPoolMaxLifetime: dbPoolMaxLifetime,
        firebaseProjectId: values[3],
        firebaseWebApiKey: values[4],
        projectId: values[5],
        environment: resolvedEnvironment,
        stripeSecretKey: values[6],
        stripePublishableKey: values[7],
        stripeWebhookSecret: values[8],
        stripePriceStandardAnnual: values[9],
        stripePriceEnhancedAnnual: values[10],
        stripePriceEnterpriseAnnual: values[11],
        oauth2JwtSecret: values[12],
        intelliToggleApiUrl: values[13],
        intelliToggleClientId: values[14],
        intelliToggleClientSecret: values[15],
        intelliToggleAdminClientId: values[16],
        intelliToggleAdminClientSecret: values[17],
        intelliToggleTenantId: values[18],
        intelliToggleProjectId: values[19],
        intelliToggleEnvironment: values[20],
        enterpriseSubmissionApiKey: values[21],
        enterpriseSubmissionRecipient: values[22],
        controlPlaneApiBaseUrl: values[23],
        controlPlaneProductLeadApiKey: values[24],
        avatarBucketName: values[25],
        publicApiBaseUrlOverride: null,
      );

      return _instance!;
    } catch (e) {
      print('Failed to fetch config secrets: $e');
      rethrow;
    }
  }

  static Future<String> _getConfigValue(
    String secretId,
    String projectId, {
    String? defaultValue,
    bool allowEmpty = false,
  }) async {
    final envValue = Platform.environment[secretId]?.trim();
    if (_isUsableValue(envValue, allowEmpty: allowEmpty)) {
      return envValue!;
    }

    final secretValue = await _tryGetSecret(secretId, projectId);
    if (_isUsableValue(secretValue, allowEmpty: allowEmpty)) {
      return secretValue!;
    }

    if (defaultValue != null) {
      return defaultValue;
    }

    throw Exception('Failed to resolve config value for $secretId');
  }

  static Future<String?> _tryGetSecret(
    String secretId,
    String projectId,
  ) async {
    final manager = _secretManager;
    if (manager == null) {
      return null;
    }
    try {
      final version = await manager.projects.secrets.versions.access(
        //the client should run through a clear " FAILED TO RESOLVE CONFIG VALUE FOR NAME" error
        'projects/$projectId/secrets/$secretId/versions/latest',
      );
      final encoded = version.payload?.data;
      return encoded == null ? null : utf8.decode(base64Decode(encoded));
    } catch (e) {
      print('Error fetching $secretId: $e');
      return null;
    }
  }

  static Future<String> _resolveBootstrapProjectId() async {
    final env = Platform.environment;
    final isProd =
        (env['ENVIRONMENT']?.trim().toLowerCase() ?? '') == 'production' ||
        (env['DCF_ENVIRONMENT']?.trim().toLowerCase() ?? '') == 'production';

    for (final candidate in [
      isProd ? env['GCP_PROJECT_ID_PROD'] : env['GCP_PROJECT_ID_DEV'],
      env['GCP_PROJECT_ID_PROD'],
      env['GCP_PROJECT_ID_DEV'],
      env['FIREBASE_PROJECT_ID'],
      env['PROJECT_ID'],
      env['GOOGLE_CLOUD_PROJECT'],
      env['GCP_PROJECT'],
      env['GCP_PROJECT_ID'],
    ]) {
      final trimmed = candidate?.trim();
      if (_isUsableValue(trimmed)) {
        return trimmed!;
      }
    }

    final metadataProjectId = await _tryGetMetadataProjectId();
    if (_isUsableValue(metadataProjectId)) {
      return metadataProjectId!;
    }

    throw StateError(
      'Unable to resolve active GCP project for config bootstrap. '
      'Set FIREBASE_PROJECT_ID, PROJECT_ID, or GOOGLE_CLOUD_PROJECT in the runtime environment.',
    );
  }

  static Future<String?> _tryGetMetadataProjectId() async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(
        Uri.parse(
          'http://metadata.google.internal/computeMetadata/v1/project/project-id',
        ),
      );
      request.headers.set('Metadata-Flavor', 'Google');

      final response = await request.close();
      if (response.statusCode != 200) {
        return null;
      }

      final body = await response.transform(SystemEncoding().decoder).join();
      final trimmed = body.trim();
      return _isUsableValue(trimmed) ? trimmed : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static void dispose() {
    _authClient?.close();
    _authClient = null;
    _secretManager = null;
    _instance = null;
  }
}

bool _isUsableValue(String? value, {bool allowEmpty = false}) {
  if (value == null) {
    return false;
  }

  return allowEmpty || value.trim().isNotEmpty;
}

bool _isProductionEnvironment(String environment) {
  final normalized = environment.trim().toLowerCase();
  return normalized == 'production' || normalized == 'prod';
}

int _defaultDbPoolMaxConnections(String environment) {
  return _isProductionEnvironment(environment) ? 3 : 1;
}

int _getPositiveIntFromEnvironment(String key, {required int defaultValue}) {
  final rawValue = Platform.environment[key]?.trim();
  if (!_isUsableValue(rawValue)) {
    return defaultValue;
  }

  final value = int.tryParse(rawValue!);
  if (value == null || value < 1) {
    throw StateError('$key must be a positive integer.');
  }

  return value;
}

Duration _getPositiveDurationFromEnvironment(
  String key, {
  required Duration defaultValue,
}) {
  final seconds = _getPositiveIntFromEnvironment(
    key,
    defaultValue: defaultValue.inSeconds,
  );
  return Duration(seconds: seconds);
}

String _normalizedUrl(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return '';
  }

  return trimmed.replaceFirst(RegExp(r'/+$'), '');
}

String _requiredNormalizedUrl(
  List<String> envKeys, {
  required String description,
}) {
  for (final envKey in envKeys) {
    final normalized = _normalizedUrl(Platform.environment[envKey]);
    if (normalized.isNotEmpty) {
      return normalized;
    }
  }

  throw StateError(
    'Missing required $description. Set one of: ${envKeys.join(', ')}',
  );
}

Set<String> _parseCsvList(String? raw) {
  if (!_isUsableValue(raw)) {
    return const <String>{};
  }

  return raw!
      .split(',')
      .map(_normalizedUrl)
      .where((value) => value.isNotEmpty)
      .toSet();
}

Set<String> _firebaseHostingOrigins(String? siteName) {
  if (!_isUsableValue(siteName)) {
    return const <String>{};
  }

  final trimmed = siteName!.trim();
  return {
    'https://$trimmed.firebaseapp.com',
    'https://$trimmed.web.app',
    'https://$trimmed--*.firebaseapp.com',
    'https://$trimmed--*.web.app',
  };
}

void _validateProxyConfiguration({
  required String dbProxyHost,
  required int dbProxyPort,
}) {
  if (dbProxyHost.trim().isEmpty) {
    throw StateError(
      'DB_PROXY_HOST is required. DartCloudFunctions connects to Cloud SQL through the proxy sidecar.',
    );
  }

  if (dbProxyPort <= 0) {
    throw StateError('DB_PROXY_PORT must be greater than zero.');
  }
}
