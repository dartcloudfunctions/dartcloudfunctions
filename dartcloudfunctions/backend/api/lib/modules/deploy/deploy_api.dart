import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:dartcloudfunctions_api/modules/deploy/azure_deployment_config.dart';
import 'package:dartcloudfunctions_api/modules/deploy/deployment_lifecycle_notifier.dart';
import 'package:dartcloudfunctions_api/modules/deploy/deployment_hosting_model.dart';
import 'package:dartcloudfunctions_api/modules/deploy/pubspec_validation.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_impersonation_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/azure_arm_deployment_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

final class DeploymentArtifactException implements Exception {
  final String message;
  final Map<String, dynamic>? details;

  const DeploymentArtifactException(this.message, {this.details});

  @override
  String toString() => message;
}

final class DeploymentArtifactPackage {
  final String zipPath;
  final Map<String, dynamic> manifest;

  const DeploymentArtifactPackage({
    required this.zipPath,
    required this.manifest,
  });
}

final class _GsUriParts {
  final String bucketName;
  final String objectPath;

  const _GsUriParts({required this.bucketName, required this.objectPath});
}

final class AzureBlobArtifactSource {
  final String storageAccountName;
  final String containerName;
  final String objectPath;

  const AzureBlobArtifactSource({
    required this.storageAccountName,
    required this.containerName,
    required this.objectPath,
  });
}

const String deploymentSubmissionsDisabledCode =
    'DEPLOYMENT_SUBMISSIONS_DISABLED';
const String azureFederatedIdentityMismatchCode =
    'AZURE_FEDERATED_IDENTITY_MISMATCH';
const String deploymentMonitoringTimeoutCode = 'DEPLOYMENT_MONITORING_TIMEOUT';
const int defaultDeploymentScriptTimeoutSeconds = 480;
const int defaultDeploymentLongRunningSeconds = 300;

Map<String, dynamic> deploymentSubmissionsDisabledPayload() => {
  'error':
      'Cloud deployment submissions are disabled in this environment. Use the stable dev or production backend for real provider deployments.',
  'code': deploymentSubmissionsDisabledCode,
};

Map<String, dynamic> buildDeploymentMonitoringTimeoutDetails({
  required String provider,
  required Duration timeout,
  String stdout = '',
  String stderr = '',
  Map<String, dynamic>? artifact,
}) {
  final details = buildProviderDeploymentFailureDetails(
    provider: provider,
    stdout: stdout,
    stderr: stderr,
    artifact: artifact,
  );

  details.addAll({
    'errorCode': deploymentMonitoringTimeoutCode,
    'summary':
        'Deployment did not reach a terminal provider status before the backend monitoring timeout.',
    'timeoutSeconds': timeout.inSeconds,
    'expectedAction':
        'Check provider build or rollout logs for the last submitted operation, then retry the deployment after the provider-side blocker is resolved.',
  });

  return details;
}

final class DeploymentCommandTimeoutException extends TimeoutException {
  final String cloud;
  final String stdout;
  final String stderr;

  DeploymentCommandTimeoutException({
    required this.cloud,
    required Duration timeout,
    this.stdout = '',
    this.stderr = '',
  }) : super(
         'Deployment script timed out after ${timeout.inSeconds} seconds',
         timeout,
       );
}

Map<String, dynamic> buildProviderDeploymentFailureDetails({
  required String provider,
  required String stdout,
  required String stderr,
  Map<String, dynamic>? artifact,
}) {
  final details = <String, dynamic>{
    if (stdout.isNotEmpty) 'stdoutTail': _tailForFailureDetails(stdout),
    if (stderr.isNotEmpty) 'stderrTail': _tailForFailureDetails(stderr),
    if (artifact != null) 'artifact': artifact,
  };

  if (provider.toLowerCase() == 'azure' &&
      _isAzureFederatedIdentityMismatch(stderr)) {
    details.addAll({
      'errorCode': azureFederatedIdentityMismatchCode,
      'summary':
          'Azure rejected the projected Kubernetes service account token because no federated identity credential matches its subject.',
      'expectedAction':
          'Regenerate and verify the Azure WIF bootstrap from the stable DCF dev or production backend so Azure trusts the backend service-account subject. Preview namespace runners must not execute real Azure deployments.',
      'azureCredentialHint':
          'The Azure federated identity credential subject must match the backend GKE_SERVICE_ACCOUNT_SUBJECT value for the environment that runs the deployment.',
    });
    final subject = _extractAzureFederatedIdentitySubject(stderr);
    if (subject != null) {
      details['federatedIdentitySubject'] = subject;
    }
  }

  return details;
}

bool _isAzureFederatedIdentityMismatch(String stderr) {
  final normalized = stderr.toLowerCase();
  return normalized.contains('aadsts700213') ||
      normalized.contains('no matching federated identity record');
}

String? _extractAzureFederatedIdentitySubject(String stderr) {
  final match = RegExp(r"subject '([^']+)'").firstMatch(stderr);
  final value = match?.group(1)?.trim();
  if (value == null || value.isEmpty) {
    return null;
  }
  return value;
}

String _tailForFailureDetails(String value, {int maxChars = 2500}) {
  if (value.length <= maxChars) return value;
  return value.substring(value.length - maxChars);
}

final class DeploymentArchiveValidation {
  final List<String> entries;
  final List<String> dartEntries;
  final bool hasDockerfile;
  final bool hasPubspecYaml;
  final String? error;

  const DeploymentArchiveValidation({
    required this.entries,
    required this.dartEntries,
    required this.hasDockerfile,
    required this.hasPubspecYaml,
    this.error,
  });

  bool get isValid =>
      error == null &&
      hasDockerfile &&
      hasPubspecYaml &&
      dartEntries.isNotEmpty;

  List<String> get missing => <String>[
    if (!hasDockerfile) 'Dockerfile',
    if (!hasPubspecYaml) 'pubspec.yaml',
    if (dartEntries.isEmpty) '*.dart',
  ];

  Map<String, dynamic> toJson() {
    return {
      'entries': entries.take(20).toList(),
      'dartEntries': dartEntries.take(10).toList(),
      'hasDockerfile': hasDockerfile,
      'hasPubspecYaml': hasPubspecYaml,
      'missing': missing,
      if (error != null) 'error': error,
    };
  }
}

String inferDeploymentCodeEntryFileName(
  String? source, {
  String fallback = 'main.dart',
}) {
  final trimmed = source?.trim() ?? '';
  if (trimmed.isEmpty || deploymentArtifactLooksLikeInlineText(trimmed)) {
    return fallback;
  }

  String fileName = '';
  if (trimmed.startsWith('gs://')) {
    final withoutScheme = trimmed.substring('gs://'.length);
    final slashIndex = withoutScheme.indexOf('/');
    fileName = slashIndex == -1
        ? withoutScheme
        : withoutScheme.substring(slashIndex + 1).split('/').last;
  } else if (trimmed.startsWith('s3://')) {
    final withoutScheme = trimmed.substring('s3://'.length);
    final slashIndex = withoutScheme.indexOf('/');
    fileName = slashIndex == -1
        ? withoutScheme
        : withoutScheme.substring(slashIndex + 1).split('/').last;
  } else if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    fileName = uri == null || uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last;
  } else {
    fileName = trimmed.split(RegExp(r'[\\/]')).last;
  }

  if (fileName.isEmpty) {
    return fallback;
  }

  final withoutTimestampPrefix = RegExp(
    r'^\d{8,}-(.+\.dart)$',
  ).firstMatch(fileName)?.group(1);
  final normalized = withoutTimestampPrefix ?? fileName;
  if (!normalized.endsWith('.dart')) {
    return fallback;
  }
  return normalized;
}

bool deploymentArtifactLooksLikeInlineText(String source) {
  final trimmed = source.trim();
  return trimmed.contains('\n') ||
      trimmed.contains('\r') ||
      trimmed.contains('class ') ||
      trimmed.contains('import ') ||
      trimmed.contains('FROM ') ||
      trimmed.contains('dependencies:');
}

DeploymentArchiveValidation validateDeploymentArchiveEntries(
  Iterable<String> entries, {
  String? error,
}) {
  final normalized = entries
      .map((entry) => entry.replaceAll('\\', '/').trim())
      .where((entry) => entry.isNotEmpty)
      .toList(growable: false);
  final hasDockerfile = normalized.any(
    (entry) => entry == 'Dockerfile' || entry.endsWith('/Dockerfile'),
  );
  final hasPubspecYaml = normalized.any(
    (entry) => entry == 'pubspec.yaml' || entry.endsWith('/pubspec.yaml'),
  );
  final dartEntries = normalized
      .where((entry) => entry.endsWith('.dart') && !entry.endsWith('/'))
      .toList(growable: false);

  return DeploymentArchiveValidation(
    entries: normalized,
    dartEntries: dartEntries,
    hasDockerfile: hasDockerfile,
    hasPubspecYaml: hasPubspecYaml,
    error: error,
  );
}

String? validateDeploymentDartEntrypointSource(
  String source, {
  String entryFileName = 'main.dart',
}) {
  final trimmed = source.trim();
  if (trimmed.isEmpty) {
    return 'Deployment entrypoint $entryFileName cannot be empty.';
  }

  if (!RegExp(r'\bmain\s*\(').hasMatch(trimmed)) {
    return 'Deployment entrypoint $entryFileName must declare a Dart '
        'main() function.';
  }

  return null;
}

final class _ArtifactBuildEntry {
  final String fieldName;
  final String? source;
  final String destinationName;

  const _ArtifactBuildEntry({
    required this.fieldName,
    required this.source,
    required this.destinationName,
  });
}

final class _ArtifactSourceOverrideCandidate {
  final String fieldName;
  final String source;
  final DateTime uploadedAt;

  const _ArtifactSourceOverrideCandidate({
    required this.fieldName,
    required this.source,
    required this.uploadedAt,
  });
}

Map<String, String> selectRecentArtifactSourceOverrides(
  Iterable<String> storagePaths, {
  required DateTime updatedAfter,
  DateTime? now,
}) {
  final recentCutoff = (now ?? DateTime.now().toUtc()).subtract(
    const Duration(hours: 24),
  );
  final threshold = updatedAfter.toUtc().isAfter(recentCutoff)
      ? updatedAfter.toUtc()
      : recentCutoff;
  final selected = <String, _ArtifactSourceOverrideCandidate>{};

  for (final storagePath in storagePaths) {
    final fileName = _extractUploadedArtifactFileName(storagePath);
    if (fileName == null) {
      continue;
    }

    final match = RegExp(r'^(\d{8,})-(.+)$').firstMatch(fileName);
    if (match == null) {
      continue;
    }

    final timestamp = int.tryParse(match.group(1)!);
    final originalFileName = match.group(2)?.trim() ?? '';
    final fieldName = _artifactFieldNameForUploadedFile(originalFileName);
    if (timestamp == null || fieldName == null) {
      continue;
    }

    final uploadedAt = DateTime.fromMillisecondsSinceEpoch(
      timestamp,
      isUtc: true,
    );
    if (uploadedAt.isBefore(threshold)) {
      continue;
    }

    final existing = selected[fieldName];
    if (existing == null || uploadedAt.isAfter(existing.uploadedAt)) {
      selected[fieldName] = _ArtifactSourceOverrideCandidate(
        fieldName: fieldName,
        source: storagePath,
        uploadedAt: uploadedAt,
      );
    }
  }

  return {
    for (final candidate in selected.values)
      candidate.fieldName: candidate.source,
  };
}

bool requiresExplicitDeploymentArtifacts({
  required bool strictArtifactValidationEnabled,
  required bool hasExplicitArtifactSource,
}) {
  return strictArtifactValidationEnabled && !hasExplicitArtifactSource;
}

bool allowsFunctionRecordArtifactFallback({
  required bool strictArtifactValidationEnabled,
  required bool hasExplicitArtifactSource,
}) {
  return !strictArtifactValidationEnabled && !hasExplicitArtifactSource;
}

String strictDeploymentArtifactValidationMessage() {
  return 'Strict artifact validation is enabled. '
      'Provide a valid artifactUri or complete artifactFiles in the deployment request. '
      'Function-record fallback is disabled.';
}

List<String> buildCompatibilityArtifactWarnings({
  required bool usedUploadOverrides,
}) {
  final warnings = <String>[
    'Compatibility fallback used function-record artifacts because the deployment request did not include explicit artifactFiles or artifactUri.',
    'This fallback is temporary. Enable DCF_DEPLOYMENT_STRICT_ARTIFACTS after the frontend sends explicit deployment artifacts.',
  ];
  if (usedUploadOverrides) {
    warnings.add(
      'Recent uploaded storage artifacts were used to override the function record for one or more deployment files.',
    );
  }
  return warnings;
}

String? _artifactFieldNameForUploadedFile(String fileName) {
  final normalized = fileName.trim().toLowerCase();
  if (normalized.isEmpty) {
    return null;
  }
  if (normalized == 'pubspec.yaml' || normalized == 'pubspec.yml') {
    return 'pubspec_yaml';
  }
  if (normalized == 'dockerfile' || normalized.endsWith('.dockerfile')) {
    return 'docker_file';
  }
  if (normalized.endsWith('.dart')) {
    return 'code_file';
  }
  return null;
}

String? _extractUploadedArtifactFileName(String storagePath) {
  final trimmed = storagePath.trim();
  if (trimmed.isEmpty) {
    return null;
  }

  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      return Uri.decodeComponent(uri.pathSegments.last);
    }
  }

  final withoutQuery = trimmed.split('?').first.split('#').first;
  final slashIndex = withoutQuery.lastIndexOf('/');
  final rawFileName = slashIndex == -1
      ? withoutQuery
      : withoutQuery.substring(slashIndex + 1);
  if (rawFileName.isEmpty) {
    return null;
  }

  return Uri.decodeComponent(rawFileName);
}

AzureBlobArtifactSource? parseAzureBlobArtifactSource(String? source) {
  final trimmed = source?.trim() ?? '';
  if (trimmed.isEmpty) {
    return null;
  }

  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      !(uri.scheme == 'http' || uri.scheme == 'https') ||
      !uri.host.contains('.blob.core.windows.net') ||
      uri.pathSegments.length < 2) {
    return null;
  }

  return AzureBlobArtifactSource(
    storageAccountName: uri.host.split('.').first,
    containerName: uri.pathSegments.first,
    objectPath: uri.pathSegments.skip(1).join('/'),
  );
}

class DeployApi {
  final PostgresPool pool;
  final AppConfiguration config;
  final RuntimeVersionService _runtimeVersionService;
  final String scriptPath;
  final String undeployScriptPath;
  final String uploadDir;
  final AzureEntraTokenService _azureTokenService = AzureEntraTokenService();
  final CredentialEncryption _credentialEncryption = CredentialEncryption();
  final GcpImpersonationService _gcpImpersonationService;
  final DeploymentLifecycleNotifier _deploymentLifecycleNotifier;
  late final bool runnerEnabled;
  late final bool deploymentSubmissionsEnabled;
  late final bool strictArtifactValidationEnabled;
  late final Duration runnerPollInterval;
  late final int runnerBatchSize;
  late final Duration deployScriptTimeout;
  late final Duration deploymentLongRunningAfter;

  static bool _awsInstalled = false;
  static bool _azureInstalled = false;
  static bool _runnerStarted = false;
  static bool _runnerTickInProgress = false;
  static int _runnerTick = 0;

  DeployApi({
    required this.pool,
    required this.config,
    required RuntimeVersionService runtimeVersionService,
    this.scriptPath = './deploy.sh',
    this.undeployScriptPath = './functions/undeploy.sh',
    this.uploadDir = '/tmp/dcf-uploads',
    bool? runnerEnabled,
    Duration? runnerPollInterval,
    int? runnerBatchSize,
    Duration? deployScriptTimeoutOverride,
    Duration? deploymentLongRunningAfter,
    GcpImpersonationService? gcpImpersonationService,
    NotificationService? notificationService,
    DeploymentLifecycleNotifier? deploymentLifecycleNotifier,
  }) : _runtimeVersionService = runtimeVersionService,
       _deploymentLifecycleNotifier =
           deploymentLifecycleNotifier ??
           DeploymentLifecycleNotifier(
             notificationService,
             appBaseUrlProvider: () => config.publicAppBaseUrl,
           ),
       _gcpImpersonationService =
           gcpImpersonationService ?? GcpImpersonationService() {
    Directory(uploadDir).createSync(recursive: true);
    this.runnerEnabled =
        runnerEnabled ?? _envBool('DCF_DEPLOYMENT_RUNNER_ENABLED', true);
    deploymentSubmissionsEnabled = _envBool(
      'DCF_DEPLOYMENT_SUBMISSIONS_ENABLED',
      true,
    );
    strictArtifactValidationEnabled = _envBool(
      'DCF_DEPLOYMENT_STRICT_ARTIFACTS',
      false,
    );
    this.runnerPollInterval =
        runnerPollInterval ??
        Duration(seconds: _envInt('DCF_DEPLOYMENT_RUNNER_POLL_SECONDS', 4));
    this.runnerBatchSize =
        (runnerBatchSize ?? _envInt('DCF_DEPLOYMENT_RUNNER_BATCH_SIZE', 2))
            .clamp(1, 20)
            .toInt();
    deployScriptTimeout =
        deployScriptTimeoutOverride ??
        Duration(
          seconds: _envInt(
            'DCF_DEPLOYMENT_SCRIPT_TIMEOUT_SECONDS',
            defaultDeploymentScriptTimeoutSeconds,
          ),
        );
    this.deploymentLongRunningAfter =
        deploymentLongRunningAfter ??
        Duration(
          seconds: _envInt(
            'DCF_DEPLOYMENT_LONG_RUNNING_SECONDS',
            defaultDeploymentLongRunningSeconds,
          ),
        );
    _startRunnerIfEnabled();
  }

  /// Call this once at server startup to pre-install CLIs
  Future<void> initializeClis() async {
    await _ensureAwsCli();
    await _ensureAzureCli();
  }

  Router get router {
    final protectedRoutes = Router()
      ..post('/deploy/aws', (request) => _legacySyncEndpointRemoved(request))
      ..post('/deploy/azure', (request) => _legacySyncEndpointRemoved(request))
      ..get('/deploy/status', _getDeploymentStatus)
      ..post('/projects/<projectId>/deployments', _createProjectDeployment)
      ..get(
        '/projects/<projectId>/deployments/<deploymentId>',
        _getProjectDeployment,
      )
      ..post(
        '/projects/<projectId>/deployments/<deploymentId>/undeploy',
        _createProjectUndeploy,
      )
      ..get(
        '/projects/<projectId>/deployments/<deploymentId>/events',
        _getProjectDeploymentEvents,
      );

    final protectedHandler = Pipeline()
        .addMiddleware(authenticateFirebaseToken(pool, config))
        .addHandler(protectedRoutes);

    return Router()..mount('/', protectedHandler);
  }

  // ---------------------------------------------------------------------------
  // New async deployment endpoints
  // ---------------------------------------------------------------------------

  Future<Response> _createProjectDeployment(
    Request request,
    String projectId,
  ) async {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final uid = userContext?['uid']?.toString();
    final tenantId = userContext?['tenant_id']?.toString();
    if (uid == null || uid.isEmpty) {
      return _unauthorized('Authentication required');
    }
    if (_isPausedSubscription(userContext?['subscription'])) {
      return _forbidden(
        'Function deployment is paused. Resume billing to continue.',
        code: 'SUBSCRIPTION_PAUSED',
      );
    }
    if (!deploymentSubmissionsEnabled) {
      return Response(
        409,
        body: jsonEncode(deploymentSubmissionsDisabledPayload()),
        headers: {'Content-Type': 'application/json'},
      );
    }

    final body = await _readJsonBody(request);
    if (body == null) {
      return _badRequest('Request body must be valid JSON');
    }

    final functionId = body['functionId']?.toString();
    final provider = body['provider']?.toString().toLowerCase();
    final requestedHostingModel = body['hostingModel']?.toString();
    final clientRequestId = body['clientRequestId']?.toString();

    if (functionId == null ||
        functionId.isEmpty ||
        provider == null ||
        provider.isEmpty) {
      return _badRequest(
        'Missing required fields',
        extra: {
          'required': ['functionId', 'provider'],
        },
      );
    }

    if (!const {'azure', 'aws', 'gcp'}.contains(provider)) {
      return _badRequest('Invalid provider. Allowed: azure, aws, gcp');
    }

    final entitlement = _entitlementForUser(userContext);
    if (!entitlement.boolean('features.compute.can_deploy', fallback: false)) {
      return _forbidden(
        'Function deployment is not available for the current subscription plan.',
        code: 'DEPLOYMENT_NOT_ALLOWED_FOR_PLAN',
        extra: {
          'planType': entitlement.planType,
          'provider': provider,
          'allowedProviders': entitlement.allowedProviders,
        },
      );
    }
    if (!entitlement.allowsProvider(provider)) {
      return _forbidden(
        '${provider.toUpperCase()} deployments are not available for the current subscription plan.',
        code: 'PROVIDER_NOT_ALLOWED_FOR_PLAN',
        extra: {
          'planType': entitlement.planType,
          'provider': provider,
          'allowedProviders': entitlement.allowedProviders,
        },
      );
    }

    var hostingModel = normalizeDeploymentHostingModel(
      provider: provider,
      requestedHostingModel: requestedHostingModel,
    );

    var target = body['target'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(body['target'] as Map<String, dynamic>)
        : <String, dynamic>{};
    var auth = body['auth'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(body['auth'] as Map<String, dynamic>)
        : <String, dynamic>{};
    final metadata = body['metadata'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(body['metadata'] as Map<String, dynamic>)
        : <String, dynamic>{};
    for (final key in [
      'accessMode',
      'access_mode',
      'accessManagement',
      'access_management',
      'visibility',
      'triggerType',
      'trigger_type',
      'allowUnauthenticated',
      'allow_unauthenticated',
    ]) {
      if (!metadata.containsKey(key) && body.containsKey(key)) {
        metadata[key] = body[key];
      }
    }

    if (provider == 'gcp') {
      final requestedRuntimeTarget = _pickString([
        requestedHostingModel,
        body['runtimeTarget'],
        body['runtime_target'],
        target['runtimeTarget'],
        target['runtime_target'],
        metadata['runtimeTarget'],
        metadata['runtime_target'],
      ]);
      if (requestedRuntimeTarget == null) {
        return _badRequest(
          'Missing required GCP runtimeTarget. Choose cloud_run or gke explicitly.',
          extra: {
            'code': 'GCP_RUNTIME_TARGET_REQUIRED',
            'required': ['target.runtimeTarget'],
          },
        );
      }

      String runtimeTarget;
      try {
        runtimeTarget = _normalizeGcpRuntimeTarget(requestedRuntimeTarget);
      } on ArgumentError catch (e) {
        return _badRequest(e.message?.toString() ?? e.toString());
      }

      if (!entitlement.allowsGcpRuntimeTarget(runtimeTarget)) {
        return _forbidden(
          'GKE runtime target is not available for the current subscription plan.',
          code: 'GCP_GKE_RUNTIME_NOT_ALLOWED_FOR_PLAN',
          extra: {
            'planType': entitlement.planType,
            'runtimeTarget': runtimeTarget,
          },
        );
      }

      hostingModel = runtimeTarget;
      target['runtimeTarget'] = runtimeTarget;
      target['runtime_target'] = runtimeTarget;
      metadata['runtimeTarget'] = runtimeTarget;
      metadata['runtime_target'] = runtimeTarget;
    }

    if (provider == 'azure') {
      final integrationConfig = await _loadIntegrationConfig(
        projectId,
        provider,
      );
      target = resolveAzureDeploymentTarget(
        target: target,
        metadata: metadata,
        integrationConfig: integrationConfig,
      );
      auth = resolveAzureDeploymentAuth(
        auth: auth,
        metadata: metadata,
        integrationConfig: integrationConfig,
      );
    }

    if (target.isNotEmpty) {
      metadata['target'] = target;
      for (final key in [
        'subscriptionId',
        'subscription_id',
        'resourceGroup',
        'resource_group',
        'managedEnvironmentName',
        'managed_environment_name',
        'containerAppName',
        'container_app_name',
        'acrName',
        'acr_name',
        'repository',
        'repository_name',
        'imageRepository',
        'image_repository',
        'region',
        'bucket',
        'bucketName',
        'codebuildProject',
        'codebuild_project',
        'appName',
        'app_name',
        'projectId',
        'project_id',
        'serviceName',
        'service_name',
        'runtimeTarget',
        'runtime_target',
        'namespace',
        'k8sNamespace',
        'k8s_namespace',
        'deploymentName',
        'deployment_name',
        'containerName',
        'container_name',
        'rolloutTimeoutSeconds',
        'rollout_timeout_seconds',
        'artifactRepository',
        'artifact_repository',
        'allowUnauthenticated',
        'allow_unauthenticated',
        'accessMode',
        'access_mode',
        'accessManagement',
        'access_management',
        'visibility',
        'triggerType',
        'trigger_type',
      ]) {
        if (!metadata.containsKey(key) && target.containsKey(key)) {
          metadata[key] = target[key];
        }
      }
    }
    if (auth.isNotEmpty) {
      metadata['auth'] = auth;
      for (final key in [
        'roleArn',
        'role_arn',
        'awsRoleArn',
        'awsWebIdentityTokenFile',
        'aws_web_identity_token_file',
        'tenantId',
        'tenant_id',
        'clientId',
        'client_id',
        'azureFederatedTokenFile',
        'azure_federated_token_file',
      ]) {
        if (!metadata.containsKey(key) && auth.containsKey(key)) {
          metadata[key] = auth[key];
        }
      }
    }

    final bodyArtifactFiles = body['artifactFiles'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(
            body['artifactFiles'] as Map<String, dynamic>,
          )
        : <String, dynamic>{};
    final metadataArtifactFiles =
        metadata['artifactFiles'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(
            metadata['artifactFiles'] as Map<String, dynamic>,
          )
        : <String, dynamic>{};
    final mergedArtifactFiles = <String, dynamic>{
      ...bodyArtifactFiles,
      ...metadataArtifactFiles,
    };
    if (mergedArtifactFiles.isNotEmpty) {
      metadata['artifactFiles'] = mergedArtifactFiles;
    }

    final codeFile = _pickString([
      body['codeFile'],
      body['code_file'],
      mergedArtifactFiles['codeFile'],
      mergedArtifactFiles['code_file'],
    ]);
    final dockerFile = _pickString([
      body['dockerFile'],
      body['docker_file'],
      body['dockerfile'],
      mergedArtifactFiles['dockerFile'],
      mergedArtifactFiles['docker_file'],
      mergedArtifactFiles['dockerfile'],
    ]);
    final pubspecYaml = _pickString([
      body['pubspecYaml'],
      body['pubspec_yaml'],
      body['yamlFile'],
      body['yaml_file'],
      mergedArtifactFiles['pubspecYaml'],
      mergedArtifactFiles['pubspec_yaml'],
      mergedArtifactFiles['yamlFile'],
      mergedArtifactFiles['yaml_file'],
    ]);

    if (codeFile != null) {
      metadata['codeFile'] = metadata['codeFile'] ?? codeFile;
      metadata['code_file'] = metadata['code_file'] ?? codeFile;
    }
    if (dockerFile != null) {
      metadata['dockerFile'] = metadata['dockerFile'] ?? dockerFile;
      metadata['docker_file'] = metadata['docker_file'] ?? dockerFile;
    }
    if (pubspecYaml != null) {
      metadata['pubspecYaml'] = metadata['pubspecYaml'] ?? pubspecYaml;
      metadata['pubspec_yaml'] = metadata['pubspec_yaml'] ?? pubspecYaml;
    }

    final subscriptionId = _pickString([
      target['subscriptionId'],
      target['subscription_id'],
    ]);
    final resourceGroup = _pickString([
      target['resourceGroup'],
      target['resource_group'],
    ]);
    final managedEnvironmentName = _pickString([
      target['managedEnvironmentName'],
      target['managed_environment_name'],
    ]);
    final containerAppName = _pickString([
      target['containerAppName'],
      target['container_app_name'],
      target['appName'],
      target['app_name'],
    ]);
    final acrName = _pickString([target['acrName'], target['acr_name']]);
    final artifactUri =
        body['artifactUri']?.toString() ?? metadata['artifactUri']?.toString();
    final artifactBucket =
        body['artifactBucket']?.toString() ??
        metadata['artifactBucket']?.toString();
    final artifactObjectPath =
        body['artifactObjectPath']?.toString() ??
        metadata['artifactObjectPath']?.toString();
    final artifactSha256 =
        body['artifactSha256']?.toString() ??
        metadata['artifactSha256']?.toString();
    final artifactSizeBytes =
        body['artifactSizeBytes'] ?? metadata['artifactSizeBytes'];

    try {
      final conn = await pool.getAppConnection();

      // Validate function exists under project
      final fnRows = await conn.execute(
        Sql.named('''
          SELECT id, tenant_id
          FROM functions
          WHERE id = @functionId
            AND project_id = @projectId
          LIMIT 1;
        '''),
        parameters: {'functionId': functionId, 'projectId': projectId},
      );

      if (fnRows.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Project or function not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final fnTenantId = fnRows.first.toColumnMap()['tenant_id']?.toString();
      if (tenantId != null &&
          fnTenantId != null &&
          fnTenantId.isNotEmpty &&
          fnTenantId != tenantId) {
        return Response(
          403,
          body: jsonEncode({'error': 'Forbidden'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final function = await _loadFunctionModel(functionId);
      if (function == null) {
        return Response.notFound(
          jsonEncode({'error': 'Project or function not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      RuntimeDeploymentDecision runtimeDecision;
      try {
        runtimeDecision = await _runtimeVersionService
            .resolveRuntimeForDeployment(function.runtime);
      } on ArgumentError catch (e) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Deployment blocked by runtime policy',
            'message': e.message?.toString() ?? e.toString(),
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      metadata['runtimeVersion'] = runtimeDecision.version;
      metadata['runtime_version'] = runtimeDecision.version;
      if (runtimeDecision.warnings.isNotEmpty) {
        metadata['runtimeWarnings'] = runtimeDecision.warnings;
        metadata['runtime_warnings'] = runtimeDecision.warnings;
      }
      final accessMode = _resolveFunctionAccessMode(function, metadata);
      metadata['accessMode'] = accessMode;
      metadata['access_mode'] = accessMode;
      metadata['accessManagement'] = accessMode;
      metadata['access_management'] = accessMode;
      metadata['allowUnauthenticated'] = accessMode == 'public';
      metadata['allow_unauthenticated'] = accessMode == 'public';
      metadata['triggerType'] = function.triggerType ?? accessMode;
      metadata['trigger_type'] = function.triggerType ?? accessMode;
      if (provider == 'gcp') {
        target['accessMode'] = accessMode;
        target['access_mode'] = accessMode;
        target['allowUnauthenticated'] = accessMode == 'public';
        target['allow_unauthenticated'] = accessMode == 'public';
        metadata['target'] = target;
      }

      final inserted = await conn.execute(
        Sql.named('''
          INSERT INTO deployments (
            project_id,
            function_id,
            provider,
            hosting_model,
            status,
            attempt_number,
            requested_by_uid,
            tenant_id,
            client_request_id,
            artifact_uri,
            artifact_bucket,
            artifact_object_path,
            artifact_sha256,
            artifact_size_bytes,
            azure_subscription_id,
            azure_resource_group,
            azure_managed_env_name,
            azure_container_app_name,
            azure_acr_name,
            metadata
          ) VALUES (
            @projectId,
            @functionId,
            @provider,
            @hostingModel,
            'queued',
            1,
            @uid,
            @tenantId,
            @clientRequestId,
            @artifactUri,
            @artifactBucket,
            @artifactObjectPath,
            @artifactSha256,
            @artifactSizeBytes,
            @subscriptionId,
            @resourceGroup,
            @managedEnvironmentName,
            @containerAppName,
            @acrName,
            @metadata::jsonb
          )
          RETURNING id, status;
        '''),
        parameters: {
          'projectId': projectId,
          'functionId': functionId,
          'provider': provider,
          'hostingModel': hostingModel,
          'uid': uid,
          'tenantId': tenantId,
          'clientRequestId': clientRequestId,
          'artifactUri': artifactUri,
          'artifactBucket': artifactBucket,
          'artifactObjectPath': artifactObjectPath,
          'artifactSha256': artifactSha256,
          'artifactSizeBytes': _toNullableInt(artifactSizeBytes),
          'subscriptionId': subscriptionId,
          'resourceGroup': resourceGroup,
          'managedEnvironmentName': managedEnvironmentName,
          'containerAppName': containerAppName,
          'acrName': acrName,
          'metadata': jsonEncode(metadata),
        },
      );

      final deploymentId = inserted.first.toColumnMap()['id'].toString();
      final status = inserted.first.toColumnMap()['status'].toString();

      await conn.execute(
        Sql.named('''
          INSERT INTO deployment_events (
            deployment_id,
            event_type,
            level,
            message,
            details
          ) VALUES (
            @deploymentId,
            'deployment.queued',
            'info',
            'Deployment request accepted and queued.',
            @details::jsonb
          );
        '''),
        parameters: {
          'deploymentId': deploymentId,
          'details': jsonEncode({
            'provider': provider,
            'hostingModel': hostingModel,
            'accessMode': accessMode,
            'allowUnauthenticated': accessMode == 'public',
            'runtimeVersion': runtimeDecision.version,
            if (runtimeDecision.warnings.isNotEmpty)
              'runtimeWarnings': runtimeDecision.warnings,
            if (clientRequestId != null) 'clientRequestId': clientRequestId,
            if (artifactUri != null) 'artifactUri': artifactUri,
          }),
        },
      );

      return Response(
        202,
        body: jsonEncode({
          'success': true,
          'deploymentId': deploymentId,
          'status': status,
          'message': 'Deployment accepted and queued.',
          if (runtimeDecision.warnings.isNotEmpty)
            'warnings': runtimeDecision.warnings,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('uq_deployments_client_request_id')) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Duplicate clientRequestId',
            'message': 'A deployment with this clientRequestId already exists.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }
      return Response.internalServerError(
        body: jsonEncode({
          'error': 'Failed to create deployment',
          'details': msg,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> _getProjectDeployment(
    Request request,
    String projectId,
    String deploymentId,
  ) async {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final uid = userContext?['uid']?.toString();
    final tenantId = userContext?['tenant_id']?.toString();
    if (uid == null || uid.isEmpty) {
      return _unauthorized('Authentication required');
    }
    if (!_looksLikeUuid(deploymentId)) {
      return _badRequest('deploymentId must be a valid UUID');
    }

    try {
      final conn = await pool.getAppConnection();
      final rows = await conn.execute(
        Sql.named('''
          SELECT
            id,
            project_id,
            function_id,
            provider,
            hosting_model,
            status,
            attempt_number,
            requested_by_uid,
            tenant_id,
            artifact_uri,
            artifact_bucket,
            artifact_object_path,
            artifact_sha256,
            artifact_size_bytes,
            image_ref,
            endpoint,
            azure_subscription_id,
            azure_resource_group,
            azure_managed_env_name,
            azure_container_app_name,
            azure_acr_name,
            client_request_id,
            error_code,
            error_message,
            metadata,
            started_at,
            completed_at,
            created_at,
            updated_at
          FROM deployments
          WHERE project_id = @projectId
            AND id = @deploymentId
          LIMIT 1;
        '''),
        parameters: {'projectId': projectId, 'deploymentId': deploymentId},
      );

      if (rows.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final row = rows.first.toColumnMap();
      final rowTenantId = row['tenant_id']?.toString();
      if (tenantId != null &&
          rowTenantId != null &&
          rowTenantId.isNotEmpty &&
          rowTenantId != tenantId) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      return Response.ok(
        jsonEncode({'success': true, 'deployment': _deploymentResponse(row)}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({
          'error': 'Failed to fetch deployment',
          'details': e.toString(),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> _createProjectUndeploy(
    Request request,
    String projectId,
    String deploymentId,
  ) async {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final uid = userContext?['uid']?.toString();
    final tenantId = userContext?['tenant_id']?.toString();
    if (uid == null || uid.isEmpty) {
      return _unauthorized('Authentication required');
    }
    if (!_looksLikeUuid(deploymentId)) {
      return _badRequest('deploymentId must be a valid UUID');
    }

    try {
      final conn = await pool.getAppConnection();
      final rows = await conn.execute(
        Sql.named('''
          SELECT
            id,
            project_id,
            function_id,
            provider,
            hosting_model,
            status,
            attempt_number,
            requested_by_uid,
            tenant_id,
            image_ref,
            endpoint,
            azure_subscription_id,
            azure_resource_group,
            azure_managed_env_name,
            azure_container_app_name,
            azure_acr_name,
            metadata
          FROM deployments
          WHERE project_id = @projectId
            AND id = @deploymentId
          LIMIT 1;
        '''),
        parameters: {'projectId': projectId, 'deploymentId': deploymentId},
      );

      if (rows.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final source = rows.first.toColumnMap();
      final rowTenantId = source['tenant_id']?.toString();
      if (tenantId != null &&
          rowTenantId != null &&
          rowTenantId.isNotEmpty &&
          rowTenantId != tenantId) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final sourceStatus =
          source['status']?.toString().trim().toLowerCase() ?? '';
      final sourceEndpoint = source['endpoint']?.toString().trim() ?? '';
      if (sourceStatus == 'undeploy_succeeded' ||
          sourceStatus == 'undeployed') {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Deployment already undeployed',
            'message': 'This deployment has already been torn down.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (sourceStatus != 'succeeded' && sourceEndpoint.isEmpty) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Deployment is not currently live',
            'message':
                'Only a live deployment can be undeployed. Wait for deployment success first.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final functionId = source['function_id']?.toString();
      if (functionId == null || functionId.isEmpty) {
        return Response.internalServerError(
          body: jsonEncode({
            'error': 'Invalid deployment state',
            'message': 'Deployment is missing function_id.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final existingUndeployRows = await conn.execute(
        Sql.named('''
          SELECT id
          FROM deployments
          WHERE function_id = @functionId
            AND status IN ('undeploy_queued', 'undeploying')
          ORDER BY created_at DESC
          LIMIT 1;
        '''),
        parameters: {'functionId': functionId},
      );

      if (existingUndeployRows.isNotEmpty) {
        return Response(
          409,
          body: jsonEncode({
            'error': 'Undeploy already in progress',
            'message':
                'An undeploy operation is already queued or running for this function.',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final sourceMetadata = _asJsonMap(source['metadata']);
      final function = await _loadFunctionModel(functionId);
      if (function == null) {
        return Response.notFound(
          jsonEncode({'error': 'Function not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final undeployMetadata = _buildUndeployMetadata(
        source: source,
        sourceMetadata: sourceMetadata,
        function: function,
      );

      final inserted = await conn.execute(
        Sql.named('''
          INSERT INTO deployments (
            project_id,
            function_id,
            provider,
            hosting_model,
            status,
            attempt_number,
            requested_by_uid,
            tenant_id,
            client_request_id,
            image_ref,
            endpoint,
            azure_subscription_id,
            azure_resource_group,
            azure_managed_env_name,
            azure_container_app_name,
            azure_acr_name,
            metadata
          ) VALUES (
            @projectId,
            @functionId,
            @provider,
            @hostingModel,
            'undeploy_queued',
            @attemptNumber,
            @uid,
            @tenantId,
            @clientRequestId,
            @imageRef,
            @endpoint,
            @subscriptionId,
            @resourceGroup,
            @managedEnvironmentName,
            @containerAppName,
            @acrName,
            @metadata::jsonb
          )
          RETURNING id, status;
        '''),
        parameters: {
          'projectId': projectId,
          'functionId': functionId,
          'provider': source['provider']?.toString(),
          'hostingModel': normalizeDeploymentHostingModel(
            provider: source['provider']?.toString(),
            requestedHostingModel: source['hosting_model']?.toString(),
          ),
          'attemptNumber': (_toNullableInt(source['attempt_number']) ?? 1) + 1,
          'uid': uid,
          'tenantId': tenantId,
          'clientRequestId':
              'undeploy-${deploymentId}-${DateTime.now().millisecondsSinceEpoch}',
          'imageRef': source['image_ref']?.toString(),
          'endpoint': source['endpoint']?.toString(),
          'subscriptionId': source['azure_subscription_id']?.toString(),
          'resourceGroup': source['azure_resource_group']?.toString(),
          'managedEnvironmentName': source['azure_managed_env_name']
              ?.toString(),
          'containerAppName': source['azure_container_app_name']?.toString(),
          'acrName': source['azure_acr_name']?.toString(),
          'metadata': jsonEncode(undeployMetadata),
        },
      );

      final undeployId = inserted.first.toColumnMap()['id'].toString();
      final status = inserted.first.toColumnMap()['status'].toString();

      await _appendDeploymentEvent(
        deploymentId: undeployId,
        eventType: 'undeploy.queued',
        level: 'info',
        message: 'Undeploy request accepted and queued.',
        details: {
          'sourceDeploymentId': deploymentId,
          'functionId': functionId,
          'provider': source['provider']?.toString(),
        },
      );

      return Response(
        202,
        body: jsonEncode({
          'success': true,
          'deploymentId': undeployId,
          'status': status,
          'message': 'Undeploy accepted and queued.',
          'sourceDeploymentId': deploymentId,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({
          'error': 'Failed to create undeploy request',
          'details': e.toString(),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<Response> _getProjectDeploymentEvents(
    Request request,
    String projectId,
    String deploymentId,
  ) async {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    final uid = userContext?['uid']?.toString();
    final tenantId = userContext?['tenant_id']?.toString();
    if (uid == null || uid.isEmpty) {
      return _unauthorized('Authentication required');
    }
    if (!_looksLikeUuid(deploymentId)) {
      return _badRequest('deploymentId must be a valid UUID');
    }

    final rawLimit = request.url.queryParameters['limit'];
    final limit = rawLimit == null ? 100 : int.tryParse(rawLimit);
    if (limit == null || limit < 1 || limit > 1000) {
      return _badRequest('limit must be an integer between 1 and 1000');
    }

    try {
      final conn = await pool.getAppConnection();

      final deploymentRows = await conn.execute(
        Sql.named('''
          SELECT id, tenant_id
          FROM deployments
          WHERE project_id = @projectId
            AND id = @deploymentId
          LIMIT 1;
        '''),
        parameters: {'projectId': projectId, 'deploymentId': deploymentId},
      );

      if (deploymentRows.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final rowTenantId = deploymentRows.first
          .toColumnMap()['tenant_id']
          ?.toString();
      if (tenantId != null &&
          rowTenantId != null &&
          rowTenantId.isNotEmpty &&
          rowTenantId != tenantId) {
        return Response.notFound(
          jsonEncode({'error': 'Deployment not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final eventRows = await conn.execute(
        Sql.named('''
          SELECT id, deployment_id, event_type, level, message, details, created_at
          FROM deployment_events
          WHERE deployment_id = @deploymentId
          ORDER BY created_at ASC
          LIMIT @limit;
        '''),
        parameters: {'deploymentId': deploymentId, 'limit': limit},
      );

      final events = eventRows.map((r) {
        final row = r.toColumnMap();
        return {
          'id': row['id']?.toString(),
          'deploymentId': row['deployment_id']?.toString(),
          'eventType': row['event_type']?.toString(),
          'level': row['level']?.toString(),
          'message': row['message']?.toString(),
          'details': _asJsonMap(row['details']),
          'createdAt': _asIso(row['created_at']),
        };
      }).toList();

      return Response.ok(
        jsonEncode({
          'success': true,
          'deploymentId': deploymentId,
          'events': events,
          'count': events.length,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({
          'error': 'Failed to fetch deployment events',
          'details': e.toString(),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Map<String, dynamic> _deploymentResponse(Map<String, dynamic> row) {
    final metadata = _asJsonMap(row['metadata']);
    final metadataTarget = metadata['target'] is Map
        ? (metadata['target'] as Map).map((k, v) => MapEntry(k.toString(), v))
        : <String, dynamic>{};
    final metadataResourceRefs = metadata['resourceRefs'] is Map
        ? (metadata['resourceRefs'] as Map).map(
            (k, v) => MapEntry(k.toString(), v),
          )
        : <String, dynamic>{};
    final azureTarget = <String, dynamic>{
      'subscriptionId': row['azure_subscription_id']?.toString(),
      'resourceGroup': row['azure_resource_group']?.toString(),
      'managedEnvironmentName': row['azure_managed_env_name']?.toString(),
      'containerAppName': row['azure_container_app_name']?.toString(),
      'acrName': row['azure_acr_name']?.toString(),
      'repository': _pickString([
        metadata['repository'],
        metadata['repository_name'],
        metadata['imageRepository'],
        metadata['image_repository'],
        metadataResourceRefs['imageRepository'],
      ]),
    };
    final target = metadataTarget.isNotEmpty ? metadataTarget : azureTarget;

    return {
      'id': row['id']?.toString(),
      'projectId': row['project_id']?.toString(),
      'functionId': row['function_id']?.toString(),
      'provider': row['provider']?.toString(),
      'hostingModel': normalizeDeploymentHostingModel(
        provider: row['provider']?.toString(),
        requestedHostingModel: row['hosting_model']?.toString(),
      ),
      'status': row['status']?.toString(),
      'attemptNumber': row['attempt_number'],
      'requestedByUid': row['requested_by_uid']?.toString(),
      'artifactUri': row['artifact_uri']?.toString(),
      'artifactBucket': row['artifact_bucket']?.toString(),
      'artifactObjectPath': row['artifact_object_path']?.toString(),
      'artifactSha256': row['artifact_sha256']?.toString(),
      'artifactSizeBytes': _toNullableInt(row['artifact_size_bytes']),
      'imageRef': row['image_ref']?.toString(),
      'endpoint': row['endpoint']?.toString(),
      'target': target,
      'clientRequestId': row['client_request_id']?.toString(),
      'errorCode': row['error_code']?.toString(),
      'errorMessage': row['error_message']?.toString(),
      'metadata': metadata,
      'startedAt': _asIso(row['started_at']),
      'completedAt': _asIso(row['completed_at']),
      'createdAt': _asIso(row['created_at']),
      'updatedAt': _asIso(row['updated_at']),
    };
  }

  // ---------------------------------------------------------------------------
  // Deployment queue runner
  // ---------------------------------------------------------------------------

  void _startRunnerIfEnabled() {
    if (!runnerEnabled) {
      print('[DeployRunner] Disabled via DCF_DEPLOYMENT_RUNNER_ENABLED');
      return;
    }
    if (_runnerStarted) {
      return;
    }
    _runnerStarted = true;
    print(
      '[DeployRunner] Started (poll=${runnerPollInterval.inSeconds}s, batch=$runnerBatchSize)',
    );
    unawaited(_runRunnerTick());
    Timer.periodic(runnerPollInterval, (_) {
      unawaited(_runRunnerTick());
    });
  }

  Future<void> _runRunnerTick() async {
    if (_runnerTickInProgress) {
      return;
    }
    _runnerTickInProgress = true;
    _runnerTick += 1;
    final tickId = _runnerTick;
    try {
      for (var i = 0; i < runnerBatchSize; i++) {
        final deployment = await _claimNextQueuedDeployment();
        if (deployment == null) {
          break;
        }
        await _processQueuedDeployment(deployment);
      }
    } catch (e, st) {
      print('[DeployRunner] Tick #$tickId failed: $e\n$st');
    } finally {
      _runnerTickInProgress = false;
    }
  }

  Future<Map<String, dynamic>?> _claimNextQueuedDeployment() async {
    final conn = await pool.getAppConnection();
    final rows = await conn.execute(
      Sql.named('''
        WITH next_deployment AS (
          SELECT d.id
          FROM deployments d
          WHERE d.status IN ('queued', 'undeploy_queued')
          ORDER BY d.created_at ASC
          FOR UPDATE SKIP LOCKED
          LIMIT 1
        )
        UPDATE deployments d
        SET
          status = CASE
            WHEN d.status = 'undeploy_queued' THEN 'undeploying'
            ELSE 'running'
          END,
          started_at = COALESCE(d.started_at, NOW()),
          error_code = NULL,
          error_message = NULL,
          updated_at = NOW()
        FROM next_deployment nd
        WHERE d.id = nd.id
        RETURNING
          d.id,
          d.project_id,
          d.function_id,
          d.provider,
          d.hosting_model,
          d.status,
          d.attempt_number,
          d.tenant_id,
          d.requested_by_uid,
          d.artifact_uri,
          d.artifact_bucket,
          d.artifact_object_path,
          d.artifact_sha256,
          d.artifact_size_bytes,
          d.azure_subscription_id,
          d.azure_resource_group,
          d.azure_managed_env_name,
          d.azure_container_app_name,
          d.azure_acr_name,
          d.metadata,
          d.created_at,
          d.started_at;
      '''),
    );

    if (rows.isEmpty) {
      return null;
    }
    final row = rows.first.toColumnMap();
    final deploymentId = row['id']?.toString();
    final status = row['status']?.toString().trim().toLowerCase() ?? 'running';
    if (deploymentId != null) {
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: status == 'undeploying'
            ? 'undeploy.started'
            : 'deployment.started',
        level: 'info',
        message: status == 'undeploying'
            ? 'Undeploy picked up by runner.'
            : 'Deployment picked up by runner.',
        details: {
          'runnerTick': _runnerTick,
          'provider': row['provider']?.toString(),
        },
      );
    }
    return row;
  }

  Future<void> _processQueuedDeployment(Map<String, dynamic> deployment) async {
    final deploymentId = deployment['id']?.toString() ?? '';
    if (deploymentId.isEmpty) {
      return;
    }

    final operationStatus =
        deployment['status']?.toString().trim().toLowerCase() ?? '';
    if (operationStatus == 'undeploying') {
      await _processQueuedUndeploy(deployment);
      return;
    }

    final provider = deployment['provider']?.toString().toLowerCase() ?? '';
    final projectId = deployment['project_id']?.toString();
    final metadata = _asJsonMap(deployment['metadata']);
    final functionId = deployment['function_id']?.toString();
    final function = functionId == null || functionId.isEmpty
        ? null
        : await _loadFunctionModel(functionId);
    final integrationConfig = projectId == null
        ? <String, dynamic>{}
        : await _loadIntegrationConfig(projectId, provider);
    DeploymentArtifactPackage? artifactPackage;
    String? zipPath;
    Timer? longRunningTimer;

    try {
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.validating',
        level: 'info',
        message: 'Validating deployment inputs.',
      );

      artifactPackage = await _resolveArtifactPackage(
        deployment,
        metadata,
        provider: provider,
        integrationConfig: integrationConfig,
      );
      zipPath = artifactPackage?.zipPath;
      if (zipPath == null) {
        throw Exception(
          'No deployment artifact available. Provide artifactUri, or ensure the function has code_file, docker_file, and pubspec_yaml paths.',
        );
      }

      await _updateDeploymentStatus(deploymentId, 'artifact_staged');
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.artifact_staged',
        level: 'info',
        message: 'Deployment artifact is ready.',
        details: {
          'artifactReady': true,
          if (artifactPackage != null) 'artifact': artifactPackage.manifest,
        },
      );
      final artifactWarnings = artifactPackage?.manifest['warnings'];
      if (artifactWarnings is List && artifactWarnings.isNotEmpty) {
        await _appendDeploymentEvent(
          deploymentId: deploymentId,
          eventType: 'deployment.warning',
          level: 'warning',
          message: 'Deployment used a compatibility artifact fallback.',
          details: {
            'warnings': artifactWarnings,
            'strictArtifactValidationEnabled':
                artifactPackage?.manifest['strictArtifactValidationEnabled'] ==
                true,
          },
        );
      }

      await _updateDeploymentStatus(deploymentId, 'building');
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.building',
        level: 'info',
        message: 'Starting provider deployment command.',
      );

      longRunningTimer = _scheduleDeploymentLongRunningEvent(
        deploymentId: deploymentId,
        provider: provider,
      );
      final result = await _runProviderDeployment(
        provider: provider,
        deployment: deployment,
        metadata: metadata,
        integrationConfig: integrationConfig,
        zipPath: zipPath,
        function: function,
      );

      final stdout = (result['output']?.toString() ?? '').trim();
      final stderr = (result['error']?.toString() ?? '').trim();
      final succeeded = result['success'] == true;
      final resultMarkers = result['markers'] is Map
          ? Map<String, dynamic>.from(result['markers'] as Map)
          : <String, dynamic>{};
      final successNote = provider == 'azure'
          ? 'For Azure, this means the ACR build finished and the App Service container configuration update succeeded. Container pull/startup can still continue asynchronously.'
          : 'For providers using async cloud builds, this means the trigger command succeeded.';

      if (succeeded) {
        await _persistDeploymentMetadata(
          deploymentId,
          _buildDeploymentSuccessMetadata(
            provider: provider,
            deployment: deployment,
            metadata: metadata,
            integrationConfig: integrationConfig,
            result: result,
            function: function,
          ),
        );
        await _updateDeploymentStatus(
          deploymentId,
          'succeeded',
          completedAt: true,
          imageRef: result['imageRef']?.toString(),
          endpoint: result['endpoint']?.toString(),
        );
        await _appendDeploymentEvent(
          deploymentId: deploymentId,
          eventType: 'deployment.succeeded',
          level: 'info',
          message: 'Deployment command finished successfully.',
          details: {
            if (stdout.isNotEmpty) 'stdoutTail': _tail(stdout),
            if (result['imageRef'] != null)
              'imageRef': result['imageRef'].toString(),
            if (result['endpoint'] != null)
              'endpoint': result['endpoint'].toString(),
            if (resultMarkers['configuredImage'] != null)
              'configuredImage': resultMarkers['configuredImage'].toString(),
            if (resultMarkers['appState'] != null)
              'appState': resultMarkers['appState'].toString(),
            if (resultMarkers['accessMode'] != null)
              'accessMode': resultMarkers['accessMode'].toString(),
            if (artifactPackage != null) 'artifact': artifactPackage.manifest,
            'note': successNote,
          },
        );
        await _deploymentLifecycleNotifier.notifySucceeded(
          deployment: deployment,
          function: function,
          endpoint: result['endpoint']?.toString(),
          imageRef: result['imageRef']?.toString(),
        );
      } else {
        final errorMessage = stderr.isNotEmpty
            ? stderr
            : 'Deployment command failed';
        final failureDetails = buildProviderDeploymentFailureDetails(
          provider: provider,
          stdout: stdout,
          stderr: stderr,
          artifact: artifactPackage?.manifest,
        );
        final errorCode =
            failureDetails['errorCode']?.toString() ?? 'DEPLOY_COMMAND_FAILED';
        await _updateDeploymentStatus(
          deploymentId,
          'failed',
          completedAt: true,
          errorCode: errorCode,
          errorMessage: _trimForDb(errorMessage),
        );
        await _appendDeploymentEvent(
          deploymentId: deploymentId,
          eventType: 'deployment.failed',
          level: 'error',
          message: 'Deployment command failed.',
          details: failureDetails,
        );
        await _deploymentLifecycleNotifier.notifyFailed(
          deployment: deployment,
          function: function,
          failureSummary: errorMessage,
          errorCode: errorCode,
        );
      }
    } on DeploymentCommandTimeoutException catch (e) {
      final errorMessage =
          'Deployment monitoring timed out after ${deployScriptTimeout.inSeconds} seconds without a terminal provider status.';
      final failureDetails = buildDeploymentMonitoringTimeoutDetails(
        provider: provider,
        timeout: deployScriptTimeout,
        stdout: e.stdout.trim(),
        stderr: e.stderr.trim(),
        artifact: artifactPackage?.manifest,
      );
      await _updateDeploymentStatus(
        deploymentId,
        'failed',
        completedAt: true,
        errorCode: deploymentMonitoringTimeoutCode,
        errorMessage: _trimForDb(errorMessage),
      );
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.failed',
        level: 'error',
        message: 'Deployment monitoring timed out.',
        details: failureDetails,
      );
      await _deploymentLifecycleNotifier.notifyFailed(
        deployment: deployment,
        function: function,
        failureSummary: errorMessage,
        errorCode: deploymentMonitoringTimeoutCode,
      );
    } on TimeoutException catch (e) {
      final errorMessage =
          'Deployment monitoring timed out before a terminal provider status was received: ${e.message ?? e.toString()}';
      final failureDetails = buildDeploymentMonitoringTimeoutDetails(
        provider: provider,
        timeout: e.duration ?? deployScriptTimeout,
        artifact: artifactPackage?.manifest,
      );
      await _updateDeploymentStatus(
        deploymentId,
        'failed',
        completedAt: true,
        errorCode: deploymentMonitoringTimeoutCode,
        errorMessage: _trimForDb(errorMessage),
      );
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.failed',
        level: 'error',
        message: 'Deployment monitoring timed out.',
        details: failureDetails,
      );
      await _deploymentLifecycleNotifier.notifyFailed(
        deployment: deployment,
        function: function,
        failureSummary: errorMessage,
        errorCode: deploymentMonitoringTimeoutCode,
      );
    } catch (e, st) {
      await _updateDeploymentStatus(
        deploymentId,
        'failed',
        completedAt: true,
        errorCode: 'DEPLOY_RUNNER_ERROR',
        errorMessage: _trimForDb(e.toString()),
      );
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.failed',
        level: 'error',
        message: 'Deployment failed in runner.',
        details: {
          'error': e.toString(),
          'stack': _trimForDb(st.toString()),
          if (artifactPackage != null) 'artifact': artifactPackage.manifest,
          if (e is DeploymentArtifactException && e.details != null)
            'artifactError': e.details,
        },
      );
      await _deploymentLifecycleNotifier.notifyFailed(
        deployment: deployment,
        function: function,
        failureSummary: e.toString(),
        errorCode: 'DEPLOY_RUNNER_ERROR',
      );
    } finally {
      longRunningTimer?.cancel();
      if (zipPath != null) {
        await _cleanup(zipPath);
      }
    }
  }

  Timer? _scheduleDeploymentLongRunningEvent({
    required String deploymentId,
    required String provider,
  }) {
    final delay = deploymentLongRunningAfter;
    if (delay <= Duration.zero || delay >= deployScriptTimeout) {
      return null;
    }

    return Timer(delay, () {
      unawaited(
        _appendDeploymentLongRunningEvent(
          deploymentId: deploymentId,
          provider: provider,
          elapsed: delay,
        ),
      );
    });
  }

  Future<void> _appendDeploymentLongRunningEvent({
    required String deploymentId,
    required String provider,
    required Duration elapsed,
  }) async {
    try {
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'deployment.long_running',
        level: 'warning',
        message:
            'Deployment is taking longer than expected. Still waiting for provider status.',
        details: {
          'provider': provider,
          'elapsedSeconds': elapsed.inSeconds,
          'timeoutSeconds': deployScriptTimeout.inSeconds,
        },
      );
    } catch (e) {
      print(
        '[DeployRunner] Failed to append long-running event for $deploymentId: $e',
      );
    }
  }

  Future<void> _processQueuedUndeploy(Map<String, dynamic> deployment) async {
    final deploymentId = deployment['id']?.toString() ?? '';
    if (deploymentId.isEmpty) {
      return;
    }

    final provider = deployment['provider']?.toString().toLowerCase() ?? '';
    final projectId = deployment['project_id']?.toString();
    final metadata = _asJsonMap(deployment['metadata']);

    try {
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'undeploy.validating',
        level: 'info',
        message: 'Validating undeploy inputs.',
      );

      final functionId = deployment['function_id']?.toString();
      if (functionId == null || functionId.isEmpty) {
        throw Exception('Undeploy operation is missing function_id.');
      }

      final function = await _loadFunctionModel(functionId);
      if (function == null) {
        throw Exception('Function $functionId not found for undeploy.');
      }

      final integrationConfig = projectId == null
          ? <String, dynamic>{}
          : await _loadIntegrationConfig(projectId, provider);

      final result = await _runProviderUndeploy(
        provider: provider,
        deployment: deployment,
        metadata: metadata,
        integrationConfig: integrationConfig,
        function: function,
      );

      final stdout = (result['output']?.toString() ?? '').trim();
      final stderr = (result['error']?.toString() ?? '').trim();
      final succeeded = result['success'] == true;

      if (succeeded) {
        await _updateDeploymentStatus(
          deploymentId,
          'undeploy_succeeded',
          completedAt: true,
          endpoint: '',
        );
        await _markSourceDeploymentUndeployed(metadata);
        await _markFunctionUndeployed(function.id);
        await _appendDeploymentEvent(
          deploymentId: deploymentId,
          eventType: 'undeploy.succeeded',
          level: 'info',
          message: 'Runtime resources were removed successfully.',
          details: {
            if (stdout.isNotEmpty) 'stdoutTail': _tail(stdout),
            if (metadata['sourceDeploymentId'] != null)
              'sourceDeploymentId': metadata['sourceDeploymentId'].toString(),
          },
        );
      } else {
        final errorMessage = stderr.isNotEmpty
            ? stderr
            : 'Undeploy command failed';
        await _updateDeploymentStatus(
          deploymentId,
          'undeploy_failed',
          completedAt: true,
          errorCode: 'UNDEPLOY_COMMAND_FAILED',
          errorMessage: _trimForDb(errorMessage),
        );
        await _appendDeploymentEvent(
          deploymentId: deploymentId,
          eventType: 'undeploy.failed',
          level: 'error',
          message: 'Undeploy command failed.',
          details: {
            if (stdout.isNotEmpty) 'stdoutTail': _tail(stdout),
            if (stderr.isNotEmpty) 'stderrTail': _tail(stderr),
          },
        );
      }
    } catch (e, st) {
      await _updateDeploymentStatus(
        deploymentId,
        'undeploy_failed',
        completedAt: true,
        errorCode: 'UNDEPLOY_RUNNER_ERROR',
        errorMessage: _trimForDb(e.toString()),
      );
      await _appendDeploymentEvent(
        deploymentId: deploymentId,
        eventType: 'undeploy.failed',
        level: 'error',
        message: 'Undeploy failed in runner.',
        details: {'error': e.toString(), 'stack': _trimForDb(st.toString())},
      );
    }
  }

  Future<Map<String, dynamic>> _runProviderDeployment({
    required String provider,
    required Map<String, dynamic> deployment,
    required Map<String, dynamic> metadata,
    required Map<String, dynamic> integrationConfig,
    required String zipPath,
    FunctionModel? function,
  }) async {
    final auth = metadata['auth'] is Map
        ? Map<String, dynamic>.from(metadata['auth'] as Map)
        : <String, dynamic>{};

    if (provider == 'azure') {
      final subscriptionId = _pickString([
        deployment['azure_subscription_id'],
        metadata['subscriptionId'],
        metadata['subscription_id'],
        integrationConfig['subscriptionId'],
        integrationConfig['subscription_id'],
      ]);
      final resourceGroup = _pickString([
        deployment['azure_resource_group'],
        metadata['resourceGroup'],
        metadata['resource_group'],
        integrationConfig['resourceGroup'],
        integrationConfig['resource_group'],
      ]);
      final acrName = _pickString([
        deployment['azure_acr_name'],
        metadata['acrName'],
        metadata['acr_name'],
        integrationConfig['acrName'],
        integrationConfig['acr_name'],
      ]);
      final appName = _pickString([
        deployment['azure_container_app_name'],
        metadata['appName'],
        metadata['app_name'],
        metadata['containerAppName'],
        metadata['container_app_name'],
        integrationConfig['appName'],
        integrationConfig['app_name'],
        integrationConfig['containerAppName'],
        integrationConfig['container_app_name'],
      ]);
      final repository = sanitizeAzureAcrRepositoryName(
        _pickString([
              metadata['repository'],
              metadata['repository_name'],
              metadata['imageRepository'],
              metadata['image_repository'],
              integrationConfig['repository'],
              integrationConfig['repository_name'],
              integrationConfig['imageRepository'],
              integrationConfig['image_repository'],
              appName,
              function?.name,
            ]) ??
            'dcf-function',
        fallback: function?.name ?? appName ?? 'dcf-function',
      );
      final tenantId = _pickString([
        auth['tenantId'],
        auth['tenant_id'],
        metadata['tenantId'],
        metadata['tenant_id'],
        integrationConfig['tenantId'],
        integrationConfig['tenant_id'],
      ]);
      final clientId = _pickString([
        auth['clientId'],
        auth['client_id'],
        metadata['clientId'],
        metadata['client_id'],
        integrationConfig['clientId'],
        integrationConfig['client_id'],
      ]);
      final federatedTokenFile = resolveAzureFederatedTokenFile(
        auth: auth,
        metadata: metadata,
        integrationConfig: integrationConfig,
      );

      final missing = <String>[
        if (subscriptionId == null) 'subscriptionId',
        if (resourceGroup == null) 'resourceGroup',
        if (acrName == null) 'acrName',
        if (appName == null) 'appName',
        if (tenantId == null) 'tenantId',
        if (clientId == null) 'clientId',
      ];
      if (missing.isNotEmpty) {
        throw Exception(
          'Missing Azure deployment params: ${missing.join(', ')}',
        );
      }

      await _updateDeploymentStatus(deployment['id'].toString(), 'deploying');
      await _appendDeploymentEvent(
        deploymentId: deployment['id'].toString(),
        eventType: 'deployment.deploying',
        level: 'info',
        message: 'Submitting Azure deployment.',
        details: {
          'subscriptionId': subscriptionId,
          'resourceGroup': resourceGroup,
          'acrName': acrName,
          'appName': appName,
          'repository': repository,
          if (tenantId != null) 'tenantId': tenantId,
          if (clientId != null) 'clientId': clientId,
        },
      );

      final additionalEnv = <String, String>{
        if (tenantId != null) 'AZURE_TENANT_ID': tenantId,
        if (clientId != null) 'AZURE_CLIENT_ID': clientId,
        if (federatedTokenFile != null)
          'AZURE_FEDERATED_TOKEN_FILE': federatedTokenFile,
      };

      return _executeDeployment(
        cloud: 'azure',
        zipFile: zipPath,
        params: [
          'subscription_id=$subscriptionId',
          'resource_group=$resourceGroup',
          'acr_name=$acrName',
          'app_name=$appName',
          'repository=$repository',
        ],
        userId: deployment['requested_by_uid']?.toString() ?? 'runner',
        tenantId: deployment['tenant_id']?.toString(),
        extraEnv: additionalEnv.isEmpty ? null : additionalEnv,
      );
    }

    if (provider == 'aws') {
      final region = _pickString([
        metadata['region'],
        integrationConfig['region'],
      ]);
      final bucket = _pickString([
        metadata['bucket'],
        metadata['bucketName'],
        integrationConfig['bucket'],
        integrationConfig['bucket_name'],
      ]);
      final codebuildProject = _pickString([
        metadata['codebuildProject'],
        metadata['codebuild_project'],
        integrationConfig['codebuildProject'],
        integrationConfig['codebuild_project'],
      ]);
      final ecrRepositoryUri = _pickString([
        metadata['ecrRepositoryUri'],
        metadata['ecr_repository_uri'],
        integrationConfig['ecrRepositoryUri'],
        integrationConfig['ecr_repository_uri'],
      ]);
      final lambdaExecutionRoleArn = _pickString([
        metadata['lambdaExecutionRoleArn'],
        metadata['lambda_execution_role_arn'],
        integrationConfig['lambdaExecutionRoleArn'],
        integrationConfig['lambda_execution_role_arn'],
      ]);
      final roleArn = _pickString([
        auth['roleArn'],
        auth['role_arn'],
        auth['awsRoleArn'],
        metadata['roleArn'],
        metadata['role_arn'],
        metadata['awsRoleArn'],
        integrationConfig['role_arn'],
      ]);
      final webIdentityTokenFile = _pickString([
        auth['awsWebIdentityTokenFile'],
        auth['aws_web_identity_token_file'],
        auth['oidcTokenPath'],
        auth['oidc_token_path'],
        metadata['awsWebIdentityTokenFile'],
        metadata['aws_web_identity_token_file'],
        metadata['oidcTokenPath'],
        metadata['oidc_token_path'],
        metadata['AWS_WEB_IDENTITY_TOKEN_FILE'],
        integrationConfig['web_identity_token_file'],
        integrationConfig['awsWebIdentityTokenFile'],
        integrationConfig['aws_web_identity_token_file'],
        integrationConfig['oidcTokenPath'],
        integrationConfig['oidc_token_path'],
        integrationConfig['AWS_WEB_IDENTITY_TOKEN_FILE'],
      ]);

      final functionName =
          _pickString([
            metadata['lambdaFunctionName'],
            metadata['functionName'],
            metadata['remoteFunctionName'],
          ]) ??
          (function == null ? null : _sanitizeAwsLambdaName(function.name));

      final missing = <String>[
        if (region == null) 'region',
        if (bucket == null) 'bucket',
        if (codebuildProject == null) 'codebuildProject',
        if (ecrRepositoryUri == null) 'ecrRepositoryUri',
        if (lambdaExecutionRoleArn == null) 'lambdaExecutionRoleArn',
        if (roleArn == null) 'roleArn',
        if (functionName == null) 'functionName',
      ];
      if (missing.isNotEmpty) {
        throw Exception(
          'Missing AWS deployment params: ${missing.join(', ')}. '
          'Ensure AWS integration is connected with OIDC (role_arn) or pass auth.roleArn.',
        );
      }

      await _updateDeploymentStatus(deployment['id'].toString(), 'deploying');
      await _appendDeploymentEvent(
        deploymentId: deployment['id'].toString(),
        eventType: 'deployment.deploying',
        level: 'info',
        message: 'Submitting AWS deployment.',
        details: {
          'region': region,
          'bucket': bucket,
          'codebuildProject': codebuildProject,
          'ecrRepositoryUri': ecrRepositoryUri,
          'lambdaExecutionRoleArn': lambdaExecutionRoleArn,
          if (roleArn != null) 'roleArn': roleArn,
        },
      );

      final additionalEnv = <String, String>{
        if (region != null) 'AWS_REGION': region,
        if (roleArn != null) 'AWS_ROLE_ARN': roleArn,
        if (webIdentityTokenFile != null)
          'AWS_WEB_IDENTITY_TOKEN_FILE': webIdentityTokenFile,
      };

      return _executeDeployment(
        cloud: 'aws',
        zipFile: zipPath,
        params: [
          'region=$region',
          'bucket=$bucket',
          'codebuild_project=$codebuildProject',
          'ecr_repository_uri=$ecrRepositoryUri',
          'lambda_execution_role_arn=$lambdaExecutionRoleArn',
          'function_name=$functionName',
        ],
        userId: deployment['requested_by_uid']?.toString() ?? 'runner',
        tenantId: deployment['tenant_id']?.toString(),
        extraEnv: additionalEnv.isEmpty ? null : additionalEnv,
      );
    }

    if (provider == 'gcp') {
      final accessMode = _resolveFunctionAccessMode(function, metadata);
      final runtimeTarget = _normalizeGcpRuntimeTarget(
        _pickString([
          metadata['runtimeTarget'],
          metadata['runtime_target'],
          integrationConfig['runtimeTarget'],
          integrationConfig['runtime_target'],
        ]),
      );
      final projectId = _pickString([
        metadata['projectId'],
        metadata['project_id'],
        integrationConfig['projectId'],
        integrationConfig['project_id'],
        Platform.environment['GOOGLE_CLOUD_PROJECT'],
        Platform.environment['GCP_PROJECT'],
      ]);
      final region = _pickString([
        metadata['region'],
        metadata['gcpRegion'],
        metadata['gcp_region'],
        integrationConfig['region'],
        integrationConfig['gcp_region'],
        Platform.environment['GCP_REGION'],
      ]);
      final artifactRepository = _pickString([
        metadata['artifactRepository'],
        metadata['artifact_repository'],
        integrationConfig['artifactRepository'],
        integrationConfig['artifact_repository'],
      ]);
      final rawServiceName = _pickString([
        metadata['serviceName'],
        metadata['service_name'],
        metadata['appName'],
        metadata['app_name'],
        deployment['function_id'],
      ]);
      final serviceName = _sanitizeGcpWorkloadName(rawServiceName);
      final namespace = _pickString([
        metadata['namespace'],
        metadata['k8sNamespace'],
        metadata['k8s_namespace'],
        integrationConfig['namespace'],
        integrationConfig['k8s_namespace'],
      ]);
      final deploymentName = _pickString([
        metadata['deploymentName'],
        metadata['deployment_name'],
        integrationConfig['deploymentName'],
        integrationConfig['deployment_name'],
      ]);
      final containerName = _pickString([
        metadata['containerName'],
        metadata['container_name'],
        integrationConfig['containerName'],
        integrationConfig['container_name'],
      ]);
      final rolloutTimeoutSeconds = _pickString([
        metadata['rolloutTimeoutSeconds'],
        metadata['rollout_timeout_seconds'],
        integrationConfig['rolloutTimeoutSeconds'],
        integrationConfig['rollout_timeout_seconds'],
      ]);
      final serviceAccountEmail = _pickString([
        integrationConfig['serviceAccountEmail'],
        integrationConfig['service_account_email'],
      ]);

      final missing = <String>[
        if (projectId == null) 'projectId',
        if (region == null) 'region',
        if (artifactRepository == null) 'artifactRepository',
        if (runtimeTarget == 'cloud_run' && serviceName == null) 'serviceName',
        if (runtimeTarget == 'gke' && namespace == null) 'namespace',
        if (runtimeTarget == 'gke' && deploymentName == null) 'deploymentName',
        if (runtimeTarget == 'gke' && containerName == null) 'containerName',
        if (serviceAccountEmail == null) 'serviceAccountEmail',
      ];
      if (missing.isNotEmpty) {
        throw Exception('Missing GCP deployment params: ${missing.join(', ')}');
      }

      await _updateDeploymentStatus(deployment['id'].toString(), 'deploying');
      await _appendDeploymentEvent(
        deploymentId: deployment['id'].toString(),
        eventType: 'deployment.deploying',
        level: 'info',
        message: 'Submitting GCP deployment.',
        details: {
          'runtimeTarget': runtimeTarget,
          'projectId': projectId,
          'region': region,
          'artifactRepository': artifactRepository,
          'accessMode': accessMode,
          'allowUnauthenticated': accessMode == 'public',
          if (serviceName != null) 'serviceName': serviceName,
          if (runtimeTarget == 'gke' && namespace != null)
            'namespace': namespace,
          if (runtimeTarget == 'gke' && deploymentName != null)
            'deploymentName': deploymentName,
          if (runtimeTarget == 'gke' && containerName != null)
            'containerName': containerName,
          if (runtimeTarget == 'gke' && rolloutTimeoutSeconds != null)
            'rolloutTimeoutSeconds': rolloutTimeoutSeconds,
        },
      );
      final additionalEnv = <String, String>{};
      if (serviceAccountEmail != null && serviceAccountEmail.isNotEmpty) {
        final workloadIdentity = resolveGcpWorkloadIdentitySettings(
          source: integrationConfig,
        );
        additionalEnv['GCP_WIF_PROVIDER_RESOURCE'] =
            workloadIdentity.providerResource;
        additionalEnv['GCP_WIF_SERVICE_ACCOUNT'] = serviceAccountEmail;
      }

      return _executeDeployment(
        cloud: 'gcp',
        zipFile: zipPath,
        params: [
          'project_id=$projectId',
          'region=$region',
          'artifact_repository=$artifactRepository',
          'runtime_target=$runtimeTarget',
          'access_mode=$accessMode',
          if (serviceName != null) 'service_name=$serviceName',
          if (runtimeTarget == 'gke') 'namespace=$namespace',
          if (runtimeTarget == 'gke') 'deployment_name=$deploymentName',
          if (runtimeTarget == 'gke') 'container_name=$containerName',
          if (runtimeTarget == 'gke' && rolloutTimeoutSeconds != null)
            'rollout_timeout_seconds=$rolloutTimeoutSeconds',
        ],
        userId: deployment['requested_by_uid']?.toString() ?? 'runner',
        tenantId: deployment['tenant_id']?.toString(),
        extraEnv: additionalEnv.isEmpty ? null : additionalEnv,
      );
    }

    throw Exception('Unsupported provider: $provider');
  }

  Future<Map<String, dynamic>> _runProviderUndeploy({
    required String provider,
    required Map<String, dynamic> deployment,
    required Map<String, dynamic> metadata,
    required Map<String, dynamic> integrationConfig,
    required FunctionModel function,
  }) async {
    final resourceRefs = metadata['resourceRefs'] is Map
        ? Map<String, dynamic>.from(metadata['resourceRefs'] as Map)
        : <String, dynamic>{};
    final auth = metadata['auth'] is Map
        ? Map<String, dynamic>.from(metadata['auth'] as Map)
        : <String, dynamic>{};

    if (provider == 'azure') {
      final federatedTokenFile = resolveAzureFederatedTokenFile(
        auth: auth,
        metadata: metadata,
        integrationConfig: integrationConfig,
      );
      final integrationRepo = ProjectIntegrationRepository(pool);
      final service = AzureArmDeploymentService(
        integrationRepository: integrationRepo,
        federatedTokenFile: federatedTokenFile,
      );
      try {
        await service.destroy(function);
        return {
          'success': true,
          'output': 'Azure ARM resources destroyed for ${function.id}',
        };
      } finally {
        service.dispose();
      }
    }

    if (provider == 'aws') {
      final region = _pickString([
        resourceRefs['region'],
        metadata['region'],
        integrationConfig['region'],
      ]);
      final roleArn = _pickString([
        auth['roleArn'],
        auth['role_arn'],
        auth['awsRoleArn'],
        metadata['roleArn'],
        metadata['role_arn'],
        metadata['awsRoleArn'],
        integrationConfig['role_arn'],
      ]);
      final webIdentityTokenFile = _pickString([
        auth['awsWebIdentityTokenFile'],
        auth['aws_web_identity_token_file'],
        auth['oidcTokenPath'],
        auth['oidc_token_path'],
        metadata['awsWebIdentityTokenFile'],
        metadata['aws_web_identity_token_file'],
        metadata['oidcTokenPath'],
        metadata['oidc_token_path'],
        metadata['AWS_WEB_IDENTITY_TOKEN_FILE'],
        integrationConfig['web_identity_token_file'],
        integrationConfig['awsWebIdentityTokenFile'],
        integrationConfig['aws_web_identity_token_file'],
        integrationConfig['oidcTokenPath'],
        integrationConfig['oidc_token_path'],
        integrationConfig['AWS_WEB_IDENTITY_TOKEN_FILE'],
      ]);
      final functionName =
          _pickString([
            resourceRefs['functionName'],
            metadata['lambdaFunctionName'],
            metadata['functionName'],
            metadata['remoteFunctionName'],
            metadata['appName'],
            metadata['app_name'],
          ]) ??
          _sanitizeAwsLambdaName(function.name);

      final missing = <String>[
        if (region == null) 'region',
        if (roleArn == null) 'roleArn',
        if (functionName.isEmpty) 'functionName',
      ];
      if (missing.isNotEmpty) {
        throw Exception('Missing AWS undeploy params: ${missing.join(', ')}');
      }

      final additionalEnv = <String, String>{
        'AWS_REGION': region!,
        'AWS_ROLE_ARN': roleArn!,
        if (webIdentityTokenFile != null)
          'AWS_WEB_IDENTITY_TOKEN_FILE': webIdentityTokenFile,
      };

      return _executeUndeploy(
        cloud: 'aws',
        params: ['region=$region', 'function_name=$functionName'],
        userId: deployment['requested_by_uid']?.toString() ?? 'runner',
        tenantId: deployment['tenant_id']?.toString(),
        extraEnv: additionalEnv,
      );
    }

    if (provider == 'gcp') {
      final projectId = _pickString([
        resourceRefs['projectId'],
        metadata['projectId'],
        metadata['project_id'],
        integrationConfig['projectId'],
        integrationConfig['project_id'],
        Platform.environment['GOOGLE_CLOUD_PROJECT'],
        Platform.environment['GCP_PROJECT'],
      ]);
      final region = _pickString([
        resourceRefs['region'],
        metadata['region'],
        metadata['gcpRegion'],
        metadata['gcp_region'],
        integrationConfig['region'],
        integrationConfig['gcp_region'],
        Platform.environment['GCP_REGION'],
      ]);
      final serviceName = _pickString([
        resourceRefs['serviceName'],
        metadata['serviceName'],
        metadata['service_name'],
      ]);
      final namespace = _pickString([
        resourceRefs['namespace'],
        metadata['namespace'],
        metadata['k8sNamespace'],
        metadata['k8s_namespace'],
        integrationConfig['namespace'],
        integrationConfig['k8s_namespace'],
      ]);
      final deploymentName = _pickString([
        resourceRefs['deploymentName'],
        metadata['deploymentName'],
        metadata['deployment_name'],
        integrationConfig['deploymentName'],
        integrationConfig['deployment_name'],
      ]);
      final runtimeTarget =
          (_pickString([
                    resourceRefs['runtimeTarget'],
                    metadata['runtimeTarget'],
                    metadata['runtime_target'],
                    deployment['hosting_model'],
                  ]) ??
                  'cloud_run')
              .toLowerCase()
              .replaceAll('-', '_');
      final serviceAccountEmail = _pickString([
        integrationConfig['serviceAccountEmail'],
        integrationConfig['service_account_email'],
      ]);

      final params = <String>[
        if (projectId != null) 'project_id=$projectId',
        if (region != null) 'region=$region',
      ];
      if (serviceAccountEmail == null || serviceAccountEmail.isEmpty) {
        throw Exception(
          'Missing GCP undeploy auth: connected GCP integrations must include serviceAccountEmail.',
        );
      }
      final additionalEnv = <String, String>{};
      final workloadIdentity = resolveGcpWorkloadIdentitySettings(
        source: integrationConfig,
      );
      additionalEnv['GCP_WIF_PROVIDER_RESOURCE'] =
          workloadIdentity.providerResource;
      additionalEnv['GCP_WIF_SERVICE_ACCOUNT'] = serviceAccountEmail;

      if (runtimeTarget == 'cloud_run' || runtimeTarget == 'cloudrun') {
        if (serviceName == null || region == null || projectId == null) {
          throw Exception(
            'Missing GCP Cloud Run undeploy params: projectId, region, serviceName',
          );
        }
        params.addAll(['mode=cloud_run', 'service_name=$serviceName']);
      } else {
        if (namespace == null || deploymentName == null || projectId == null) {
          throw Exception(
            'Missing GCP GKE undeploy params: projectId, namespace, deploymentName',
          );
        }
        params.addAll([
          'mode=gke',
          'namespace=$namespace',
          'deployment_name=$deploymentName',
        ]);
      }

      return _executeUndeploy(
        cloud: 'gcp',
        params: params,
        userId: deployment['requested_by_uid']?.toString() ?? 'runner',
        tenantId: deployment['tenant_id']?.toString(),
        extraEnv: additionalEnv.isEmpty ? null : additionalEnv,
      );
    }

    throw Exception('Unsupported provider for undeploy: $provider');
  }

  Future<DeploymentArtifactPackage?> _resolveArtifactPackage(
    Map<String, dynamic> deployment,
    Map<String, dynamic> metadata, {
    required String provider,
    required Map<String, dynamic> integrationConfig,
  }) async {
    final resolutionNotes = <String>[];
    final artifactUri = _pickString([
      deployment['artifact_uri'],
      metadata['artifactUri'],
      metadata['artifact_uri'],
      metadata['zipFilePath'],
      metadata['zip_path'],
    ]);

    if (artifactUri != null) {
      final path = await _downloadArtifactUriToZip(
        artifactUri,
        provider: provider,
        integrationConfig: integrationConfig,
      );
      if (path != null) {
        final validation = await _inspectArtifactZip(path);
        if (validation.isValid) {
          return DeploymentArtifactPackage(
            zipPath: path,
            manifest: {
              'source': 'artifact_uri',
              'artifactUri': artifactUri,
              'validation': validation.toJson(),
            },
          );
        }
        await _cleanup(path);
        resolutionNotes.add(
          'artifactUri was resolved but the archive is incomplete: '
          '${validation.missing.join(', ')}'
          '${validation.error == null ? '' : ' (${validation.error})'}',
        );
      } else {
        resolutionNotes.add(
          'artifactUri was provided but could not be downloaded: $artifactUri',
        );
      }
    }

    final requestArtifactFiles = _extractArtifactFileSources(metadata);
    final hasExplicitArtifactSource =
        artifactUri != null ||
        requestArtifactFiles.values.any(
          (value) => value != null && value.trim().isNotEmpty,
        );
    if (requestArtifactFiles.values.any(
      (value) => value != null && value.trim().isNotEmpty,
    )) {
      try {
        return await _buildZipFromArtifactSources(
          label: 'request_metadata',
          sourceFields: requestArtifactFiles,
          resolutionNotes: resolutionNotes,
          provider: provider,
          integrationConfig: integrationConfig,
          runtimeVersion: _pickString([
            deployment['runtime'],
            metadata['runtime'],
            metadata['runtimeVersion'],
            metadata['runtime_version'],
          ]),
        );
      } on DeploymentArtifactException catch (e) {
        resolutionNotes.add(e.message);
      }
    }

    if (!allowsFunctionRecordArtifactFallback(
      strictArtifactValidationEnabled: strictArtifactValidationEnabled,
      hasExplicitArtifactSource: hasExplicitArtifactSource,
    )) {
      final attempts = resolutionNotes.isEmpty
          ? <String>[
              'No explicit artifactUri or artifactFiles were provided in the deployment request.',
            ]
          : resolutionNotes;
      throw DeploymentArtifactException(
        requiresExplicitDeploymentArtifacts(
              strictArtifactValidationEnabled: strictArtifactValidationEnabled,
              hasExplicitArtifactSource: hasExplicitArtifactSource,
            )
            ? strictDeploymentArtifactValidationMessage()
            : 'Explicit deployment artifact resolution failed. '
                  'Function-record fallback was skipped because the deployment request supplied artifactFiles or artifactUri.',
        details: {
          'attempts': attempts,
          'strictArtifactValidationEnabled': strictArtifactValidationEnabled,
          'required': ['artifactUri', 'artifactFiles'],
        },
      );
    }

    final functionId = deployment['function_id']?.toString();
    if (functionId == null || functionId.isEmpty) {
      if (resolutionNotes.isEmpty) {
        return null;
      }
      throw DeploymentArtifactException(
        'No valid deployment artifact available.',
        details: {'attempts': resolutionNotes},
      );
    }

    return _buildZipFromFunctionFiles(
      deployment,
      resolutionNotes: resolutionNotes,
      provider: provider,
      integrationConfig: integrationConfig,
    );
  }

  Future<String?> _downloadArtifactUriToZip(
    String artifactUri, {
    required String provider,
    required Map<String, dynamic> integrationConfig,
  }) async {
    final trimmed = artifactUri.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    if (trimmed.startsWith('gs://')) {
      final out =
          '$uploadDir/deploy-artifact-${DateTime.now().millisecondsSinceEpoch}.zip';
      final ok = await _downloadGsUriToFile(
        trimmed,
        out,
        provider: provider,
        integrationConfig: integrationConfig,
      );
      return ok ? out : null;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final out =
          '$uploadDir/deploy-artifact-${DateTime.now().millisecondsSinceEpoch}.zip';
      final ok = await _downloadHttpToFile(trimmed, out);
      return ok ? out : null;
    }

    final local = File(trimmed);
    if (await local.exists()) {
      final out =
          '$uploadDir/deploy-artifact-${DateTime.now().millisecondsSinceEpoch}.zip';
      await local.copy(out);
      return out;
    }
    return null;
  }

  Future<DeploymentArtifactPackage?> _buildZipFromFunctionFiles(
    Map<String, dynamic> deployment, {
    required List<String> resolutionNotes,
    required String provider,
    required Map<String, dynamic> integrationConfig,
  }) async {
    final functionId = deployment['function_id']?.toString();
    if (functionId == null || functionId.isEmpty) {
      return null;
    }

    final conn = await pool.getAppConnection();
    try {
      final rows = await conn.execute(
        Sql.named('''
          SELECT code_file, docker_file, pubspec_yaml, runtime, updated_at
          FROM functions
          WHERE id = @functionId
          LIMIT 1;
        '''),
        parameters: {'functionId': functionId},
      );

      if (rows.isEmpty) {
        if (resolutionNotes.isEmpty) {
          return null;
        }
        throw DeploymentArtifactException(
          'Function artifact metadata was not found for $functionId.',
          details: {'attempts': resolutionNotes, 'functionId': functionId},
        );
      }

      final row = rows.first.toColumnMap();
      final functionUpdatedAt = row['updated_at'] is DateTime
          ? (row['updated_at'] as DateTime).toUtc()
          : DateTime.tryParse(row['updated_at']?.toString() ?? '')?.toUtc() ??
                DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      final sourceFields = <String, String?>{
        'code_file': row['code_file']?.toString(),
        'docker_file': row['docker_file']?.toString(),
        'pubspec_yaml': row['pubspec_yaml']?.toString(),
      };
      final uploadOverrides = await _discoverArtifactSourceOverrides(
        deployment: deployment,
        functionUpdatedAt: functionUpdatedAt,
        resolutionNotes: resolutionNotes,
      );
      for (final entry in uploadOverrides.entries) {
        sourceFields[entry.key] = entry.value;
      }

      final artifactPackage = await _buildZipFromArtifactSources(
        label: uploadOverrides.isEmpty
            ? 'function_record'
            : 'function_record_with_upload_overrides',
        sourceFields: sourceFields,
        provider: provider,
        integrationConfig: integrationConfig,
        runtimeVersion: row['runtime']?.toString(),
        functionId: functionId,
        resolutionNotes: resolutionNotes,
      );
      return DeploymentArtifactPackage(
        zipPath: artifactPackage.zipPath,
        manifest: {
          ...artifactPackage.manifest,
          'warnings': buildCompatibilityArtifactWarnings(
            usedUploadOverrides: uploadOverrides.isNotEmpty,
          ),
          'strictArtifactValidationEnabled': strictArtifactValidationEnabled,
        },
      );
    } finally {
      await conn.close();
    }
  }

  Future<Map<String, String>> _discoverArtifactSourceOverrides({
    required Map<String, dynamic> deployment,
    required DateTime functionUpdatedAt,
    required List<String> resolutionNotes,
  }) async {
    final provider = deployment['provider']?.toString().trim().toLowerCase();
    final projectId = deployment['project_id']?.toString().trim();
    final requestedByUid = deployment['requested_by_uid']?.toString().trim();
    if (provider != 'azure' ||
        projectId == null ||
        projectId.isEmpty ||
        requestedByUid == null ||
        requestedByUid.isEmpty) {
      return const <String, String>{};
    }

    final prefix = 'projects/$projectId/users/$requestedByUid/files/';
    try {
      final integrationConfig = await _loadIntegrationConfig(
        projectId,
        provider!,
      );
      if (integrationConfig.isEmpty) {
        return const <String, String>{};
      }

      final uploadedSources = await _listAzureArtifactUploadSources(
        integrationConfig: integrationConfig,
        prefix: prefix,
      );
      final overrides = selectRecentArtifactSourceOverrides(
        uploadedSources,
        updatedAfter: functionUpdatedAt,
      );
      if (overrides.isNotEmpty) {
        resolutionNotes.add(
          'Using recent uploaded artifact overrides: ${overrides.keys.join(', ')}',
        );
      }
      return overrides;
    } catch (error) {
      resolutionNotes.add('Recent uploaded artifact discovery failed: $error');
      return const <String, String>{};
    }
  }

  Future<List<String>> _listAzureArtifactUploadSources({
    required Map<String, dynamic> integrationConfig,
    required String prefix,
  }) async {
    final storageAccountName = _pickString([
      integrationConfig['storageAccountName'],
      integrationConfig['storage_account_name'],
    ]);
    final containerName = _pickString([
      integrationConfig['bucketName'],
      integrationConfig['bucket_name'],
      integrationConfig['containerName'],
      integrationConfig['container_name'],
    ]);
    if (storageAccountName == null ||
        storageAccountName.isEmpty ||
        containerName == null ||
        containerName.isEmpty) {
      return const <String>[];
    }

    final token = await _resolveAzureStorageAccessToken(integrationConfig);
    final client = HttpClient();
    final sources = <String>[];
    var marker = '';

    try {
      do {
        final queryParameters = <String, String>{
          'restype': 'container',
          'comp': 'list',
          'prefix': prefix,
          'maxresults': '200',
          if (marker.isNotEmpty) 'marker': marker,
        };
        final request = await client.getUrl(
          Uri.https(
            '$storageAccountName.blob.core.windows.net',
            '/$containerName',
            queryParameters,
          ),
        );
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.headers.set(
          'x-ms-date',
          HttpDate.format(DateTime.now().toUtc()),
        );
        request.headers.set('x-ms-version', '2023-11-03');

        final response = await request.close();
        final body = await utf8.decodeStream(response);
        if (response.statusCode != 200) {
          throw Exception(
            'Azure Blob list failed: ${response.statusCode} $body',
          );
        }

        final blobNames = RegExp(
          r'<Name>([^<]+)</Name>',
          caseSensitive: false,
        ).allMatches(body).map((match) => match.group(1)?.trim() ?? '');
        for (final blobName in blobNames) {
          if (blobName.isEmpty) {
            continue;
          }
          sources.add(
            'https://$storageAccountName.blob.core.windows.net/'
            '$containerName/${_azureBlobPath(blobName)}',
          );
        }

        marker =
            RegExp(
              r'<NextMarker>([^<]*)</NextMarker>',
              caseSensitive: false,
            ).firstMatch(body)?.group(1)?.trim() ??
            '';
      } while (marker.isNotEmpty);
    } finally {
      client.close(force: true);
    }

    return sources;
  }

  Future<String> _resolveAzureStorageAccessToken(
    Map<String, dynamic> integrationConfig,
  ) async {
    final tenantId = _pickString([
      integrationConfig['tenantId'],
      integrationConfig['tenant_id'],
    ]);
    final clientId = _pickString([
      integrationConfig['clientId'],
      integrationConfig['client_id'],
    ]);
    final authType =
        _pickString([
          integrationConfig['authType'],
          integrationConfig['auth_type'],
        ]) ??
        'workload_identity_federation';

    if (tenantId == null ||
        tenantId.isEmpty ||
        clientId == null ||
        clientId.isEmpty) {
      throw Exception(
        'Connected Azure integration is missing tenant_id or client_id.',
      );
    }

    if (authType == 'client_secret') {
      final encryptedSecret = _pickString([
        integrationConfig['encryptedSecret'],
        integrationConfig['encrypted_secret'],
      ]);
      if (encryptedSecret == null || encryptedSecret.isEmpty) {
        throw Exception(
          'Connected Azure integration is missing encrypted client secret.',
        );
      }

      return _azureTokenService.acquireTokenWithSecret(
        tenantId: tenantId,
        clientId: clientId,
        clientSecret: _credentialEncryption.decrypt(encryptedSecret),
        scopes: const [AzureEntraTokenService.storageScope],
      );
    }

    return _azureTokenService.acquireTokenWithAssertion(
      tenantId: tenantId,
      clientId: clientId,
      scopes: const [AzureEntraTokenService.storageScope],
    );
  }

  String _azureBlobPath(String objectPath) {
    return objectPath.split('/').map(Uri.encodeComponent).join('/');
  }

  Future<bool> _downloadAnyFileToPath(
    String source,
    String destPath, {
    required String provider,
    required Map<String, dynamic> integrationConfig,
  }) async {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    if (trimmed.startsWith('gs://')) {
      return _downloadGsUriToFile(
        trimmed,
        destPath,
        provider: provider,
        integrationConfig: integrationConfig,
      );
    }
    final azureBlobSource = parseAzureBlobArtifactSource(trimmed);
    if (azureBlobSource != null &&
        provider == 'azure' &&
        integrationConfig.isNotEmpty) {
      final downloaded = await _downloadAzureBlobUriToFile(
        azureBlobSource,
        destPath,
        integrationConfig: integrationConfig,
      );
      if (downloaded) {
        return true;
      }
    }
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return _downloadHttpToFile(trimmed, destPath);
    }
    final src = File(trimmed);
    if (await src.exists()) {
      await src.copy(destPath);
      return true;
    }

    if (deploymentArtifactLooksLikeInlineText(trimmed)) {
      await File(destPath).writeAsString(source);
      return true;
    }
    return false;
  }

  Future<bool> _downloadAzureBlobUriToFile(
    AzureBlobArtifactSource source,
    String destPath, {
    required Map<String, dynamic> integrationConfig,
  }) async {
    final configuredStorageAccountName = _pickString([
      integrationConfig['storageAccountName'],
      integrationConfig['storage_account_name'],
    ]);
    if (configuredStorageAccountName != null &&
        configuredStorageAccountName.isNotEmpty &&
        configuredStorageAccountName.toLowerCase() !=
            source.storageAccountName.toLowerCase()) {
      return false;
    }

    final configuredContainerName = _pickString([
      integrationConfig['bucketName'],
      integrationConfig['bucket_name'],
      integrationConfig['containerName'],
      integrationConfig['container_name'],
    ]);
    if (configuredContainerName != null &&
        configuredContainerName.isNotEmpty &&
        configuredContainerName.toLowerCase() !=
            source.containerName.toLowerCase()) {
      return false;
    }

    try {
      final token = await _resolveAzureStorageAccessToken(integrationConfig);
      final client = HttpClient();
      try {
        final request = await client.getUrl(
          Uri.https(
            '${source.storageAccountName}.blob.core.windows.net',
            '/${source.containerName}/${_azureBlobPath(source.objectPath)}',
          ),
        );
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        request.headers.set(
          'x-ms-date',
          HttpDate.format(DateTime.now().toUtc()),
        );
        request.headers.set('x-ms-version', '2023-11-03');

        final response = await request.close();
        if (response.statusCode != 200) {
          return false;
        }

        final file = File(destPath);
        await response.pipe(file.openWrite());
        return true;
      } finally {
        client.close(force: true);
      }
    } catch (_) {
      return false;
    }
  }

  Map<String, String?> _extractArtifactFileSources(
    Map<String, dynamic> metadata,
  ) {
    final artifactFiles = metadata['artifactFiles'] is Map
        ? Map<String, dynamic>.from(metadata['artifactFiles'] as Map)
        : <String, dynamic>{};
    return {
      'code_file': _pickString([
        metadata['codeFile'],
        metadata['code_file'],
        artifactFiles['codeFile'],
        artifactFiles['code_file'],
      ]),
      'docker_file': _pickString([
        metadata['dockerFile'],
        metadata['docker_file'],
        metadata['dockerfile'],
        artifactFiles['dockerFile'],
        artifactFiles['docker_file'],
        artifactFiles['dockerfile'],
      ]),
      'pubspec_yaml': _pickString([
        metadata['pubspecYaml'],
        metadata['pubspec_yaml'],
        metadata['yamlFile'],
        metadata['yaml_file'],
        artifactFiles['pubspecYaml'],
        artifactFiles['pubspec_yaml'],
        artifactFiles['yamlFile'],
        artifactFiles['yaml_file'],
      ]),
    };
  }

  Future<DeploymentArtifactPackage> _buildZipFromArtifactSources({
    required String label,
    required Map<String, String?> sourceFields,
    required List<String> resolutionNotes,
    required String provider,
    required Map<String, dynamic> integrationConfig,
    String? functionId,
    String? runtimeVersion,
  }) async {
    final tempDir = Directory(
      '$uploadDir/$label-${functionId ?? DateTime.now().millisecondsSinceEpoch}',
    );
    await tempDir.create(recursive: true);
    final entries = <_ArtifactBuildEntry>[
      _ArtifactBuildEntry(
        fieldName: 'code_file',
        source: sourceFields['code_file'],
        destinationName: inferDeploymentCodeEntryFileName(
          sourceFields['code_file'],
        ),
      ),
      _ArtifactBuildEntry(
        fieldName: 'docker_file',
        source: sourceFields['docker_file'],
        destinationName: 'Dockerfile',
      ),
      _ArtifactBuildEntry(
        fieldName: 'pubspec_yaml',
        source: sourceFields['pubspec_yaml'],
        destinationName: 'pubspec.yaml',
      ),
    ];

    try {
      final fileStates = <Map<String, dynamic>>[];
      final missing = <String>[];
      final unresolved = <String>[];
      final validationErrors = <String>[];
      final allowedRuntimeVersions = await _runtimeVersionService
          .getDeployableRuntimeVersions();

      for (final entry in entries) {
        final trimmedSource = entry.source?.trim() ?? '';
        final state = <String, dynamic>{
          'field': entry.fieldName,
          'destination': entry.destinationName,
          'sourceKind': _artifactSourceKind(trimmedSource),
          'source': _artifactSourcePreview(trimmedSource),
        };
        if (trimmedSource.isEmpty) {
          state['state'] = 'missing';
          fileStates.add(state);
          missing.add(entry.fieldName);
          continue;
        }

        final destPath = '${tempDir.path}/${entry.destinationName}';
        final ok = await _downloadAnyFileToPath(
          trimmedSource,
          destPath,
          provider: provider,
          integrationConfig: integrationConfig,
        );
        if (!ok) {
          state['state'] = 'unresolved';
          fileStates.add(state);
          unresolved.add(entry.fieldName);
          continue;
        }

        state['state'] = 'resolved';
        if (entry.fieldName == 'code_file') {
          try {
            final entrySource = await File(destPath).readAsString();
            final entryValidationError = validateDeploymentDartEntrypointSource(
              entrySource,
              entryFileName: entry.destinationName,
            );
            state['validation'] = {
              'isValid': entryValidationError == null,
              'entryFileName': entry.destinationName,
              if (entryValidationError != null) 'error': entryValidationError,
            };
            if (entryValidationError != null) {
              validationErrors.add(entryValidationError);
            }
          } catch (e) {
            final readError =
                'Unable to read deployment entrypoint '
                '${entry.destinationName}: $e';
            state['validation'] = {
              'isValid': false,
              'entryFileName': entry.destinationName,
              'error': readError,
            };
            validationErrors.add(readError);
          }
        } else if (entry.fieldName == 'docker_file') {
          try {
            final dockerfile = File(destPath);
            final dockerContent = await dockerfile.readAsString();
            final normalizedDockerfile = normalizeDockerfileForRuntime(
              dockerContent,
              runtimeVersion: runtimeVersion,
            );
            if (normalizedDockerfile != dockerContent) {
              await dockerfile.writeAsString(normalizedDockerfile);
              final dartImageTag = dartImageTagForRuntimeVersion(
                runtimeVersion,
              );
              state['normalized'] = {
                'dartImageTag': dartImageTag,
                'runtimeVersion': runtimeVersion,
              };
              resolutionNotes.add(
                'Pinned Dockerfile Dart image to dart:$dartImageTag'
                '${runtimeVersion == null || runtimeVersion.trim().isEmpty ? '' : ' for runtime $runtimeVersion'}.',
              );
            }
          } catch (e) {
            final readError = 'Unable to read deployment Dockerfile: $e';
            state['validation'] = {'isValid': false, 'error': readError};
            validationErrors.add(readError);
          }
        }
        fileStates.add(state);
      }

      final pubspecPath = File('${tempDir.path}/pubspec.yaml');
      if (await pubspecPath.exists()) {
        final pubspecContent = await pubspecPath.readAsString();
        final normalizedPubspec = normalizePubspecForDeployment(
          pubspecContent,
          runtimeVersion: runtimeVersion,
        );
        if (normalizedPubspec != pubspecContent) {
          await pubspecPath.writeAsString(normalizedPubspec);
          resolutionNotes.add(
            'Injected missing pubspec.yaml environment.sdk constraint'
            '${runtimeVersion == null || runtimeVersion.trim().isEmpty ? '' : ' from runtime $runtimeVersion'}.',
          );
        }

        final pubspecValidation = validatePubspecForDeployment(
          normalizedPubspec,
          runtimeVersion: runtimeVersion,
          allowedRuntimeVersions: allowedRuntimeVersions,
        );
        final pubspecStateIndex = fileStates.indexWhere(
          (state) => state['field'] == 'pubspec_yaml',
        );
        if (pubspecStateIndex != -1) {
          fileStates[pubspecStateIndex]['validation'] = pubspecValidation
              .toJson();
          if (normalizedPubspec != pubspecContent) {
            fileStates[pubspecStateIndex]['normalized'] = {
              'sdkConstraint': defaultSdkConstraintForRuntimeVersion(
                runtimeVersion,
              ),
            };
          }
        }
        if (!pubspecValidation.isValid && pubspecValidation.error != null) {
          validationErrors.add(pubspecValidation.error!);
        } else if (pubspecValidation.sdkConstraint != null) {
          resolutionNotes.add(
            'Validated pubspec.yaml SDK constraint: ${pubspecValidation.sdkConstraint}',
          );
        }
      }

      if (missing.isNotEmpty ||
          unresolved.isNotEmpty ||
          validationErrors.isNotEmpty) {
        final missingLabel = missing.isEmpty ? 'none' : missing.join(', ');
        final unresolvedLabel = unresolved.isEmpty
            ? 'none'
            : unresolved.join(', ');
        final validationLabel = validationErrors.isEmpty
            ? 'none'
            : validationErrors.join(' ');
        throw DeploymentArtifactException(
          'Deployment artifact is incomplete. '
          'Missing: $missingLabel. '
          'Unresolved: $unresolvedLabel. '
          'Validation: $validationLabel',
          details: {
            'source': label,
            if (functionId != null) 'functionId': functionId,
            'files': fileStates,
            'missing': missing,
            'unresolved': unresolved,
            'validationErrors': validationErrors,
            'attempts': resolutionNotes,
          },
        );
      }

      final archiveValidation = validateDeploymentArchiveEntries(
        entries.map((entry) => entry.destinationName),
      );
      final zipPath = '${tempDir.path}.zip';
      final zipOk = await _zipDirectory(tempDir.path, zipPath);
      if (!zipOk) {
        throw DeploymentArtifactException(
          'Failed to create deployment artifact archive.',
          details: {
            'source': label,
            if (functionId != null) 'functionId': functionId,
            'files': fileStates,
            'attempts': resolutionNotes,
          },
        );
      }

      return DeploymentArtifactPackage(
        zipPath: zipPath,
        manifest: {
          'source': label,
          if (functionId != null) 'functionId': functionId,
          'files': fileStates,
          'validation': archiveValidation.toJson(),
          if (resolutionNotes.isNotEmpty) 'attempts': resolutionNotes,
        },
      );
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  Future<DeploymentArchiveValidation> _inspectArtifactZip(
    String zipPath,
  ) async {
    final result = await Process.run('bash', [
      '-lc',
      r'unzip -Z1 "$1" 2>/dev/null || zipinfo -1 "$1"',
      '_',
      zipPath,
    ]);
    if (result.exitCode != 0) {
      final stderr = (result.stderr?.toString() ?? '').trim();
      return validateDeploymentArchiveEntries(
        const <String>[],
        error: stderr.isEmpty
            ? 'Unable to inspect deployment archive.'
            : stderr,
      );
    }

    final entries = LineSplitter.split(
      result.stdout?.toString() ?? '',
    ).map((line) => line.trim()).where((line) => line.isNotEmpty);
    return validateDeploymentArchiveEntries(entries);
  }

  String _artifactSourceKind(String source) {
    if (source.isEmpty) {
      return 'missing';
    }
    if (source.startsWith('gs://')) {
      return 'gcs';
    }
    if (source.startsWith('s3://')) {
      return 's3';
    }
    if (source.startsWith('http://') || source.startsWith('https://')) {
      final uri = Uri.tryParse(source);
      if (uri != null && uri.host.contains('.blob.core.windows.net')) {
        return 'azure_blob';
      }
      return 'url';
    }
    if (deploymentArtifactLooksLikeInlineText(source)) {
      return 'inline';
    }
    return File(source).isAbsolute ? 'local_file' : 'unknown';
  }

  String _artifactSourcePreview(String source) {
    if (source.isEmpty) {
      return '';
    }
    if (deploymentArtifactLooksLikeInlineText(source)) {
      return 'inline_content';
    }
    return source.length <= 160 ? source : source.substring(0, 157) + '...';
  }

  Future<bool> _downloadGsUriToFile(
    String gsUri,
    String destPath, {
    required String provider,
    required Map<String, dynamic> integrationConfig,
  }) async {
    final parsed = _parseGsUri(gsUri);
    if (parsed != null && provider == 'gcp' && integrationConfig.isNotEmpty) {
      try {
        final accessToken = await _resolveGcpAccessToken(integrationConfig);
        final client = HttpClient();
        try {
          final request = await client.getUrl(
            Uri.parse(
              'https://storage.googleapis.com/storage/v1/b/'
              '${Uri.encodeComponent(parsed.bucketName)}/o/'
              '${Uri.encodeComponent(parsed.objectPath)}?alt=media',
            ),
          );
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $accessToken',
          );
          final response = await request.close();
          if (response.statusCode == 200) {
            final file = File(destPath);
            await response.pipe(file.openWrite());
            return true;
          }
        } finally {
          client.close(force: true);
        }
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  Future<String> _resolveGcpAccessToken(
    Map<String, dynamic> integrationConfig,
  ) async {
    final authType =
        _pickString([
          integrationConfig['authType'],
          integrationConfig['auth_type'],
        ]) ??
        'workload_identity_federation';
    if (authType != 'workload_identity_federation') {
      throw Exception(
        'Legacy GCP service account key integrations are disabled. '
        'Reconnect this project through /integrations/gcp/wif/connect.',
      );
    }

    final serviceAccountEmail = _pickString([
      integrationConfig['serviceAccountEmail'],
      integrationConfig['service_account_email'],
    ]);
    if (serviceAccountEmail == null || serviceAccountEmail.isEmpty) {
      throw Exception(
        'Connected GCP integration is missing service account credentials.',
      );
    }

    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: integrationConfig,
        );
    return accessToken.accessToken;
  }

  _GsUriParts? _parseGsUri(String uri) {
    final trimmed = uri.trim();
    if (!trimmed.startsWith('gs://')) {
      return null;
    }
    final withoutScheme = trimmed.substring('gs://'.length);
    final slashIndex = withoutScheme.indexOf('/');
    if (slashIndex <= 0 || slashIndex == withoutScheme.length - 1) {
      return null;
    }

    return _GsUriParts(
      bucketName: withoutScheme.substring(0, slashIndex),
      objectPath: withoutScheme.substring(slashIndex + 1),
    );
  }

  Future<bool> _downloadHttpToFile(String uri, String destPath) async {
    final curl = await Process.run('curl', ['-fsSL', uri, '-o', destPath]);
    if (curl.exitCode == 0) {
      return true;
    }
    final wget = await Process.run('wget', ['-q', '-O', destPath, uri]);
    return wget.exitCode == 0;
  }

  Future<bool> _zipDirectory(String directoryPath, String zipPath) async {
    final result = await Process.run('bash', [
      '-lc',
      'cd "$directoryPath" && zip -qr "$zipPath" .',
    ]);
    return result.exitCode == 0;
  }

  Future<Map<String, dynamic>> _loadIntegrationConfig(
    String projectId,
    String provider,
  ) async {
    final conn = await pool.getAppConnection();
    try {
      final rows = await conn.execute(
        Sql.named('''
          SELECT config
          FROM project_integrations
          WHERE project_id = @projectId
            AND provider = @provider
            AND status = 'connected'
          ORDER BY updated_at DESC
          LIMIT 1;
        '''),
        parameters: {'projectId': projectId, 'provider': provider},
      );
      if (rows.isEmpty) {
        return <String, dynamic>{};
      }
      final config = _asJsonMap(rows.first.toColumnMap()['config']);
      if (provider == 'azure') {
        return normalizeAzureIntegrationConfig(config);
      }
      return config;
    } finally {
      await conn.close();
    }
  }

  Future<void> _appendDeploymentEvent({
    required String deploymentId,
    required String eventType,
    required String level,
    required String message,
    Map<String, dynamic>? details,
  }) async {
    try {
      final conn = await pool.getAppConnection();
      await conn.execute(
        Sql.named('''
          INSERT INTO deployment_events (
            deployment_id,
            event_type,
            level,
            message,
            details
          ) VALUES (
            @deploymentId,
            @eventType,
            @level,
            @message,
            @details::jsonb
          );
        '''),
        parameters: {
          'deploymentId': deploymentId,
          'eventType': eventType,
          'level': level,
          'message': _trimForDb(message),
          'details': jsonEncode(details ?? <String, dynamic>{}),
        },
      );
    } catch (e) {
      print('[DeployRunner] Failed to append event for $deploymentId: $e');
    }
  }

  Future<void> _updateDeploymentStatus(
    String deploymentId,
    String status, {
    bool completedAt = false,
    String? errorCode,
    String? errorMessage,
    String? imageRef,
    String? endpoint,
  }) async {
    final conn = await pool.getAppConnection();
    await conn.execute(
      Sql.named('''
        UPDATE deployments
        SET
          status = @status,
          completed_at = CASE WHEN @completedAt::boolean THEN NOW() ELSE completed_at END,
          error_code = @errorCode,
          error_message = @errorMessage,
          image_ref = COALESCE(@imageRef, image_ref),
          endpoint = COALESCE(@endpoint, endpoint),
          updated_at = NOW()
        WHERE id = @deploymentId;
      '''),
      parameters: {
        'status': status,
        'completedAt': completedAt,
        'errorCode': errorCode,
        'errorMessage': errorMessage == null ? null : _trimForDb(errorMessage),
        'imageRef': imageRef,
        'endpoint': endpoint,
        'deploymentId': deploymentId,
      },
    );
  }

  Future<FunctionModel?> _loadFunctionModel(String functionId) async {
    final conn = await pool.getAppConnection();
    try {
      final rows = await conn.execute(
        Sql.named('''
          SELECT *
          FROM functions
          WHERE id = @functionId
          LIMIT 1;
        '''),
        parameters: {'functionId': functionId},
      );
      if (rows.isEmpty) {
        return null;
      }
      return FunctionModel.fromJson(rows.first.toColumnMap());
    } finally {
      await conn.close();
    }
  }

  Map<String, dynamic> _buildUndeployMetadata({
    required Map<String, dynamic> source,
    required Map<String, dynamic> sourceMetadata,
    required FunctionModel function,
  }) {
    final metadata = Map<String, dynamic>.from(sourceMetadata);
    metadata['lifecycleAction'] = 'undeploy';
    metadata['sourceDeploymentId'] = source['id']?.toString();
    metadata['sourceStatus'] = source['status']?.toString();
    metadata['sourceEndpoint'] = source['endpoint']?.toString();
    metadata['functionName'] = metadata['functionName'] ?? function.name;
    metadata['lambdaFunctionName'] =
        metadata['lambdaFunctionName'] ?? _sanitizeAwsLambdaName(function.name);
    metadata['serviceName'] =
        metadata['serviceName'] ??
        metadata['service_name'] ??
        _sanitizeGcpWorkloadName(function.name);
    metadata['resourceRefs'] = {
      'provider': source['provider']?.toString(),
      if (source['image_ref'] != null)
        'imageRef': source['image_ref'].toString(),
      if (source['endpoint'] != null) 'endpoint': source['endpoint'].toString(),
      if (source['azure_subscription_id'] != null)
        'azureSubscriptionId': source['azure_subscription_id'].toString(),
      if (source['azure_resource_group'] != null)
        'azureResourceGroup': source['azure_resource_group'].toString(),
      if (source['azure_managed_env_name'] != null)
        'azureManagedEnvironmentName': source['azure_managed_env_name']
            .toString(),
      if (source['azure_container_app_name'] != null)
        'azureContainerAppName': source['azure_container_app_name'].toString(),
      if (source['azure_acr_name'] != null)
        'azureAcrName': source['azure_acr_name'].toString(),
      if (metadata['namespace'] != null) 'namespace': metadata['namespace'],
      if (metadata['deploymentName'] != null)
        'deploymentName': metadata['deploymentName'],
      if (metadata['deployment_name'] != null)
        'deployment_name': metadata['deployment_name'],
      if (metadata['serviceName'] != null)
        'serviceName': metadata['serviceName'],
      if (metadata['service_name'] != null)
        'service_name': metadata['service_name'],
    };
    return metadata;
  }

  Map<String, dynamic> _buildDeploymentSuccessMetadata({
    required String provider,
    required Map<String, dynamic> deployment,
    required Map<String, dynamic> metadata,
    required Map<String, dynamic> integrationConfig,
    required Map<String, dynamic> result,
    required FunctionModel? function,
  }) {
    final merged = Map<String, dynamic>.from(metadata);
    final markers = result['markers'] is Map
        ? Map<String, dynamic>.from(result['markers'] as Map)
        : <String, dynamic>{};
    final existingRefs = merged['resourceRefs'] is Map
        ? Map<String, dynamic>.from(merged['resourceRefs'] as Map)
        : <String, dynamic>{};

    if (provider == 'aws') {
      existingRefs['runtimeTarget'] =
          markers['runtimeTarget']?.toString() ?? 'lambda';
      existingRefs['functionName'] =
          _pickString([
            markers['functionName'],
            merged['lambdaFunctionName'],
            merged['functionName'],
            merged['remoteFunctionName'],
          ]) ??
          (function == null ? null : _sanitizeAwsLambdaName(function.name));
      existingRefs['region'] = _pickString([
        markers['region'],
        merged['region'],
        integrationConfig['region'],
      ]);
      existingRefs['bucket'] = _pickString([
        markers['bucket'],
        merged['bucket'],
        merged['bucketName'],
        integrationConfig['bucket'],
        integrationConfig['bucket_name'],
      ]);
      existingRefs['codebuildProject'] = _pickString([
        markers['codebuildProject'],
        merged['codebuildProject'],
        merged['codebuild_project'],
        integrationConfig['codebuild_project'],
      ]);
      existingRefs['ecrRepositoryUri'] = _pickString([
        markers['ecrRepositoryUri'],
        merged['ecrRepositoryUri'],
        merged['ecr_repository_uri'],
        integrationConfig['ecrRepositoryUri'],
        integrationConfig['ecr_repository_uri'],
      ]);
      existingRefs['lambdaExecutionRoleArn'] = _pickString([
        markers['lambdaExecutionRoleArn'],
        merged['lambdaExecutionRoleArn'],
        merged['lambda_execution_role_arn'],
        integrationConfig['lambdaExecutionRoleArn'],
        integrationConfig['lambda_execution_role_arn'],
      ]);
    } else if (provider == 'gcp') {
      existingRefs['projectId'] = _pickString([
        markers['projectId'],
        merged['projectId'],
        merged['project_id'],
        integrationConfig['projectId'],
        integrationConfig['project_id'],
      ]);
      existingRefs['region'] = _pickString([
        markers['region'],
        merged['region'],
        merged['gcpRegion'],
        merged['gcp_region'],
        integrationConfig['region'],
        integrationConfig['gcp_region'],
      ]);
      existingRefs['serviceName'] =
          _pickString([
            markers['serviceName'],
            merged['serviceName'],
            merged['service_name'],
          ]) ??
          (function == null ? null : _sanitizeGcpWorkloadName(function.name));
      existingRefs['namespace'] = _pickString([
        markers['namespace'],
        merged['namespace'],
        merged['k8sNamespace'],
        merged['k8s_namespace'],
        integrationConfig['namespace'],
        integrationConfig['k8s_namespace'],
      ]);
      existingRefs['deploymentName'] = _pickString([
        markers['deploymentName'],
        merged['deploymentName'],
        merged['deployment_name'],
        integrationConfig['deploymentName'],
        integrationConfig['deployment_name'],
      ]);
      existingRefs['containerName'] = _pickString([
        markers['containerName'],
        merged['containerName'],
        merged['container_name'],
        integrationConfig['containerName'],
        integrationConfig['container_name'],
      ]);
      existingRefs['runtimeTarget'] =
          _pickString([
            markers['runtimeTarget'],
            merged['runtimeTarget'],
            merged['runtime_target'],
          ]) ??
          'cloud_run';
      final accessMode =
          _normalizeFunctionAccessMode(
            _pickString([
              markers['accessMode'],
              merged['accessMode'],
              merged['access_mode'],
              merged['accessManagement'],
              merged['access_management'],
              merged['visibility'],
            ]),
          ) ??
          _resolveFunctionAccessMode(function, merged);
      existingRefs['accessMode'] = accessMode;
      existingRefs['allowUnauthenticated'] = accessMode == 'public';
      merged['accessMode'] = accessMode;
      merged['access_mode'] = accessMode;
      merged['allowUnauthenticated'] = accessMode == 'public';
      merged['allow_unauthenticated'] = accessMode == 'public';
    } else if (provider == 'azure') {
      existingRefs['runtimeTarget'] =
          markers['runtimeTarget']?.toString() ?? 'azure_arm';
      existingRefs['subscriptionId'] = _pickString([
        markers['subscriptionId'],
        deployment['azure_subscription_id'],
        merged['subscriptionId'],
        merged['subscription_id'],
      ]);
      existingRefs['resourceGroup'] = _pickString([
        markers['resourceGroup'],
        deployment['azure_resource_group'],
        merged['resourceGroup'],
        merged['resource_group'],
      ]);
      existingRefs['acrName'] = _pickString([
        markers['acrName'],
        deployment['azure_acr_name'],
        merged['acrName'],
        merged['acr_name'],
      ]);
      existingRefs['imageRepository'] = _pickString([
        markers['imageRepository'],
        merged['repository'],
        merged['repository_name'],
        merged['imageRepository'],
        merged['image_repository'],
        integrationConfig['repository'],
        integrationConfig['repository_name'],
        integrationConfig['imageRepository'],
        integrationConfig['image_repository'],
      ]);
      existingRefs['appName'] =
          _pickString([
            markers['appName'],
            deployment['azure_container_app_name'],
            merged['containerAppName'],
            merged['container_app_name'],
            merged['appName'],
            merged['app_name'],
          ]) ??
          function?.name;
      existingRefs['configuredImage'] = _pickString([
        markers['configuredImage'],
        merged['configuredImage'],
        merged['configured_image'],
      ]);
      existingRefs['appState'] = _pickString([
        markers['appState'],
        merged['appState'],
        merged['app_state'],
      ]);
    }

    if (result['imageRef'] != null) {
      existingRefs['imageRef'] = result['imageRef'].toString();
    }
    if (result['endpoint'] != null) {
      existingRefs['endpoint'] = result['endpoint'].toString();
    }

    merged['resourceRefs'] = existingRefs;
    return merged;
  }

  Future<void> _persistDeploymentMetadata(
    String deploymentId,
    Map<String, dynamic> metadata,
  ) async {
    final conn = await pool.getAppConnection();
    try {
      await conn.execute(
        Sql.named('''
          UPDATE deployments
          SET
            metadata = @metadata::jsonb,
            updated_at = NOW()
          WHERE id = @deploymentId;
        '''),
        parameters: {
          'deploymentId': deploymentId,
          'metadata': jsonEncode(metadata),
        },
      );
    } finally {
      await conn.close();
    }
  }

  Future<void> _markSourceDeploymentUndeployed(
    Map<String, dynamic> undeployMetadata,
  ) async {
    final sourceDeploymentId = undeployMetadata['sourceDeploymentId']
        ?.toString();
    if (sourceDeploymentId == null || sourceDeploymentId.isEmpty) {
      return;
    }
    final conn = await pool.getAppConnection();
    try {
      await conn.execute(
        Sql.named('''
          UPDATE deployments
          SET
            status = 'undeployed',
            endpoint = NULL,
            updated_at = NOW()
          WHERE id = @deploymentId;
        '''),
        parameters: {'deploymentId': sourceDeploymentId},
      );
    } finally {
      await conn.close();
    }
  }

  Future<void> _markFunctionUndeployed(String functionId) async {
    final conn = await pool.getAppConnection();
    try {
      await conn.execute(
        Sql.named('''
          UPDATE functions
          SET
            status = 'draft',
            endpoint = NULL,
            updated_at = NOW()
          WHERE id = @functionId;
        '''),
        parameters: {'functionId': functionId},
      );
    } finally {
      await conn.close();
    }
  }

  // ---------------------------------------------------------------------------
  // Deprecated endpoints
  // ---------------------------------------------------------------------------

  Future<Response> _legacySyncEndpointRemoved(Request request) async {
    return Response(
      410,
      body: jsonEncode({
        'error': 'Legacy synchronous deploy endpoints are disabled',
        'message':
            'Use POST /api/v1/projects/{projectId}/deployments and poll deployment status/events.',
      }),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Future<Response> _getDeploymentStatus(Request request) async {
    final userContext = request.context['user'] as Map<String, dynamic>?;
    if (userContext == null) return _unauthorized('Authentication required');

    final tenantIdValue = userContext['tenant_id']?.toString();
    final tenantId = (tenantIdValue == null || tenantIdValue.isEmpty)
        ? null
        : tenantIdValue;
    final conn = await pool.getAppConnection();
    final rows = await conn.execute(
      Sql.named('''
        SELECT status, COUNT(*)::int AS count
        FROM deployments
        WHERE (@tenantId::text IS NULL OR tenant_id = @tenantId)
        GROUP BY status
        ORDER BY status;
      '''),
      parameters: {'tenantId': tenantId},
    );

    final counts = <String, int>{};
    for (final row in rows) {
      final map = row.toColumnMap();
      counts[map['status'].toString()] = _toNullableInt(map['count']) ?? 0;
    }

    return Response.ok(
      jsonEncode({
        'status': 'ok',
        'runner': {
          'enabled': runnerEnabled,
          'submissionsEnabled': deploymentSubmissionsEnabled,
          'pollSeconds': runnerPollInterval.inSeconds,
          'batchSize': runnerBatchSize,
          'scriptTimeoutSeconds': deployScriptTimeout.inSeconds,
          'longRunningAfterSeconds': deploymentLongRunningAfter.inSeconds,
          'tickInProgress': _runnerTickInProgress,
          'tickCount': _runnerTick,
        },
        'deploymentCounts': counts,
      }),
      headers: {'Content-Type': 'application/json'},
    );
  }

  // ---------------------------------------------------------------------------
  // Script executor
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _executeDeployment({
    required String cloud,
    required String zipFile,
    required List<String> params,
    required String userId,
    String? tenantId,
    Map<String, String>? extraEnv,
  }) async {
    final deploymentId = DateTime.now().millisecondsSinceEpoch.toString();

    // CLIs are pre-installed at startup via initializeClis(),
    // but we still call these as a safety net.
    if (cloud == 'aws') await _ensureAwsCli();
    if (cloud == 'azure') await _ensureAzureCli();

    final args = [scriptPath, cloud, zipFile, ...params];
    final process = await Process.start(
      'bash',
      args,
      environment: extraEnv,
      includeParentEnvironment: true,
    );

    final stdout = <String>[];
    final stderr = <String>[];

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => stdout.add(l));

    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => stderr.add(l));

    final exitCode = await process.exitCode.timeout(
      deployScriptTimeout,
      onTimeout: () {
        process.kill();
        throw DeploymentCommandTimeoutException(
          cloud: cloud,
          timeout: deployScriptTimeout,
          stdout: stdout.join('\n'),
          stderr: stderr.join('\n'),
        );
      },
    );

    final stdoutText = stdout.join('\n');
    final stderrText = stderr.join('\n');
    final imageRef = _extractMarkerValue(stdoutText, 'DCF_IMAGE_REF');
    final endpoint = _extractMarkerValue(stdoutText, 'DCF_ENDPOINT');
    final markers = _extractMarkerMap(stdoutText);

    return exitCode == 0
        ? {
            'success': true,
            'output': stdoutText,
            if (imageRef != null) 'imageRef': imageRef,
            if (endpoint != null) 'endpoint': endpoint,
            if (markers.isNotEmpty) 'markers': markers,
            'deploymentId': deploymentId,
            'exitCode': exitCode,
          }
        : {
            'success': false,
            'error': stderrText,
            'output': stdoutText,
            if (imageRef != null) 'imageRef': imageRef,
            if (endpoint != null) 'endpoint': endpoint,
            if (markers.isNotEmpty) 'markers': markers,
            'deploymentId': deploymentId,
            'exitCode': exitCode,
          };
  }

  Future<Map<String, dynamic>> _executeUndeploy({
    required String cloud,
    required List<String> params,
    required String userId,
    String? tenantId,
    Map<String, String>? extraEnv,
  }) async {
    if (cloud == 'aws') await _ensureAwsCli();
    if (cloud == 'azure') await _ensureAzureCli();

    final args = [undeployScriptPath, cloud, ...params];
    final process = await Process.start(
      'bash',
      args,
      environment: extraEnv,
      includeParentEnvironment: true,
    );

    final stdout = <String>[];
    final stderr = <String>[];

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => stdout.add(l));

    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((l) => stderr.add(l));

    final exitCode = await process.exitCode.timeout(
      deployScriptTimeout,
      onTimeout: () {
        process.kill();
        throw TimeoutException(
          'Undeploy script timed out after '
          '${deployScriptTimeout.inSeconds} seconds',
        );
      },
    );

    final stdoutText = stdout.join('\n');
    final stderrText = stderr.join('\n');

    return exitCode == 0
        ? {'success': true, 'output': stdoutText, 'exitCode': exitCode}
        : {
            'success': false,
            'error': stderrText,
            'output': stdoutText,
            'exitCode': exitCode,
          };
  }

  // ---------------------------------------------------------------------------
  // CLI installers
  // ---------------------------------------------------------------------------

  Future<void> _ensureAwsCli() async {
    if (_awsInstalled) return;

    final which = await Process.run('which', ['aws']);
    if (which.exitCode == 0) {
      _awsInstalled = true;
      return;
    }

    await _runShell(
      'apt-get update -qq && apt-get install -y -qq curl unzip ca-certificates',
    );
    await _runShell(
      'curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip',
    );
    await _runShell('unzip -q /tmp/awscliv2.zip -d /tmp');
    await _runShell(
      '/tmp/aws/install --install-dir /usr/local/aws-cli --bin-dir /usr/local/bin',
    );
    await _runShell('rm -rf /tmp/awscliv2.zip /tmp/aws');

    final verify = await Process.run('aws', ['--version']);
    if (verify.exitCode != 0) {
      throw Exception('AWS CLI install failed: ${verify.stderr}');
    }
    _awsInstalled = true;
  }

  Future<void> _ensureAzureCli() async {
    if (_azureInstalled) return;

    final which = await Process.run('which', ['az']);
    if (which.exitCode == 0) {
      _azureInstalled = true;
      return;
    }

    await _runShell(
      'apt-get update -qq && apt-get install -y -qq curl gnupg lsb-release ca-certificates',
    );
    await _runShell('curl -fsSL https://aka.ms/InstallAzureCLIDeb | bash');

    final verify = await Process.run('az', ['--version']);
    if (verify.exitCode != 0) {
      throw Exception('Azure CLI install failed: ${verify.stderr}');
    }
    _azureInstalled = true;
  }

  Future<void> _runShell(String command) async {
    final result = await Process.run('bash', ['-c', command]);
    if (result.exitCode != 0) {
      throw Exception(
        'Command failed (exit ${result.exitCode}): $command\n${result.stderr}',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>?> _readJsonBody(Request request) async {
    try {
      final raw = await request.readAsString();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) return parsed;
      return null;
    } catch (_) {
      return null;
    }
  }

  bool _looksLikeUuid(String value) {
    final uuidRegex = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    return uuidRegex.hasMatch(value);
  }

  String? _asIso(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toUtc().toIso8601String();
    return value.toString();
  }

  Map<String, dynamic> _asJsonMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
    if (value is String && value.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(value);
        if (parsed is Map<String, dynamic>) return parsed;
        if (parsed is Map)
          return parsed.map((k, v) => MapEntry(k.toString(), v));
      } catch (_) {
        return {'value': value};
      }
    }
    return <String, dynamic>{};
  }

  String? _pickString(List<dynamic> values) {
    for (final value in values) {
      if (value == null) continue;
      final str = value.toString().trim();
      if (str.isNotEmpty) return str;
    }
    return null;
  }

  bool? _pickBool(List<dynamic> values) {
    for (final value in values) {
      if (value == null) continue;
      if (value is bool) return value;
      final normalized = value.toString().trim().toLowerCase();
      if (normalized.isEmpty) continue;
      if (const {'1', 'true', 'yes', 'on'}.contains(normalized)) return true;
      if (const {'0', 'false', 'no', 'off'}.contains(normalized)) {
        return false;
      }
    }
    return null;
  }

  String _resolveFunctionAccessMode(
    FunctionModel? function,
    Map<String, dynamic> metadata,
  ) {
    final target = metadata['target'] is Map
        ? Map<String, dynamic>.from(metadata['target'] as Map)
        : <String, dynamic>{};
    final accessMode = _normalizeFunctionAccessMode(
      _pickString([
        function?.triggerType,
        function?.accessManagement,
        metadata['accessMode'],
        metadata['access_mode'],
        metadata['accessManagement'],
        metadata['access_management'],
        metadata['visibility'],
        metadata['triggerType'],
        metadata['trigger_type'],
        target['accessMode'],
        target['access_mode'],
        target['visibility'],
      ]),
    );
    if (accessMode != null) return accessMode;

    final allowUnauthenticated = _pickBool([
      metadata['allowUnauthenticated'],
      metadata['allow_unauthenticated'],
      target['allowUnauthenticated'],
      target['allow_unauthenticated'],
    ]);
    if (allowUnauthenticated != null) {
      return allowUnauthenticated ? 'public' : 'private';
    }

    return 'private';
  }

  String? _normalizeFunctionAccessMode(String? value) {
    final normalized = (value ?? '').trim().toLowerCase().replaceAll('-', '_');
    if (normalized.isEmpty) return null;
    if (normalized == 'public' ||
        normalized == 'unauthenticated' ||
        normalized == 'allow_unauthenticated') {
      return 'public';
    }
    if (normalized == 'private' ||
        normalized == 'authenticated' ||
        normalized == 'require_authentication' ||
        normalized == 'no_allow_unauthenticated') {
      return 'private';
    }
    return null;
  }

  String _normalizeGcpRuntimeTarget(String? value) {
    final normalized = (value ?? '').trim().toLowerCase().replaceAll('-', '_');
    if (normalized.isEmpty) {
      throw ArgumentError('Missing required GCP runtimeTarget.');
    }
    if (normalized == 'cloudrun') return 'cloud_run';
    if (normalized == 'cloud_run' || normalized == 'gke') return normalized;
    throw ArgumentError('Unsupported GCP runtimeTarget: $value');
  }

  int? _toNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  String _tail(String value, {int maxChars = 2500}) {
    if (value.length <= maxChars) return value;
    return value.substring(value.length - maxChars);
  }

  String _trimForDb(String value, {int maxChars = 3500}) {
    final trimmed = value.trim();
    if (trimmed.length <= maxChars) return trimmed;
    return '${trimmed.substring(0, maxChars)}...';
  }

  String? _extractMarkerValue(String text, String marker) {
    final regex = RegExp('^$marker=(.+)\$', multiLine: true);
    final match = regex.firstMatch(text);
    if (match == null) return null;
    final value = match.group(1)?.trim();
    if (value == null || value.isEmpty) return null;
    return value;
  }

  Map<String, dynamic> _extractMarkerMap(String text) {
    final refs = <String, dynamic>{};
    final patterns = <String, String>{
      'DCF_RUNTIME_TARGET': 'runtimeTarget',
      'DCF_ACCESS_MODE': 'accessMode',
      'DCF_FUNCTION_NAME': 'functionName',
      'DCF_REGION': 'region',
      'DCF_BUCKET': 'bucket',
      'DCF_CODEBUILD_PROJECT': 'codebuildProject',
      'DCF_ECR_REPOSITORY_URI': 'ecrRepositoryUri',
      'DCF_LAMBDA_EXECUTION_ROLE_ARN': 'lambdaExecutionRoleArn',
      'DCF_PROJECT_ID': 'projectId',
      'DCF_SERVICE_NAME': 'serviceName',
      'DCF_NAMESPACE': 'namespace',
      'DCF_DEPLOYMENT_NAME': 'deploymentName',
      'DCF_CONTAINER_NAME': 'containerName',
      'DCF_APP_NAME': 'appName',
      'DCF_IMAGE_REPOSITORY': 'imageRepository',
      'DCF_RESOURCE_GROUP': 'resourceGroup',
      'DCF_ACR_NAME': 'acrName',
      'DCF_SUBSCRIPTION_ID': 'subscriptionId',
      'DCF_CONFIGURED_IMAGE': 'configuredImage',
      'DCF_APP_STATE': 'appState',
    };

    for (final entry in patterns.entries) {
      final value = _extractMarkerValue(text, entry.key);
      if (value != null) {
        refs[entry.value] = value;
      }
    }

    return refs;
  }

  String _sanitizeAwsLambdaName(String value) {
    var v = value.trim().replaceAll(RegExp(r'[^a-zA-Z0-9-_]'), '-');
    v = v.replaceAll(RegExp(r'-+'), '-');
    v = v.replaceAll(RegExp(r'^-+'), '');
    v = v.replaceAll(RegExp(r'-+$'), '');
    if (v.isEmpty) {
      return 'dcf-function';
    }
    if (v.length > 64) {
      v = v.substring(0, 64);
      v = v.replaceAll(RegExp(r'-+$'), '');
    }
    return v.isEmpty ? 'dcf-function' : v;
  }

  String? _sanitizeGcpWorkloadName(String? value) {
    if (value == null) return null;
    var v = value.trim().toLowerCase();
    if (v.isEmpty) return null;
    v = v.replaceAll(RegExp(r'[^a-z0-9-]'), '-');
    v = v.replaceAll(RegExp(r'-+'), '-');
    v = v.replaceAll(RegExp(r'^-+'), '');
    v = v.replaceAll(RegExp(r'-+$'), '');
    if (v.isEmpty) return null;
    if (v.length > 63) {
      v = v.substring(0, 63);
      v = v.replaceAll(RegExp(r'-+$'), '');
    }
    if (v.isEmpty) return null;
    return v;
  }

  static bool _envBool(String key, bool fallback) {
    final raw = Platform.environment[key]?.trim().toLowerCase();
    if (raw == null || raw.isEmpty) return fallback;
    if (raw == '1' || raw == 'true' || raw == 'yes' || raw == 'on') return true;
    if (raw == '0' || raw == 'false' || raw == 'no' || raw == 'off')
      return false;
    return fallback;
  }

  static int _envInt(String key, int fallback) {
    final raw = Platform.environment[key]?.trim();
    if (raw == null || raw.isEmpty) return fallback;
    return int.tryParse(raw) ?? fallback;
  }

  Future<void> _cleanup(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Response _unauthorized(String message) => Response.unauthorized(
    jsonEncode({'error': message}),
    headers: {'Content-Type': 'application/json'},
  );

  Response _badRequest(String message, {Map<String, dynamic>? extra}) =>
      Response.badRequest(
        body: jsonEncode({'error': message, ...?extra}),
        headers: {'Content-Type': 'application/json'},
      );

  Response _forbidden(
    String message, {
    String code = 'FORBIDDEN',
    Map<String, dynamic>? extra,
  }) => Response(
    403,
    body: jsonEncode({'error': message, 'code': code, ...?extra}),
    headers: {'Content-Type': 'application/json'},
  );

  DcfPlanEntitlement _entitlementForUser(Map<String, dynamic>? userContext) {
    final subscription = userContext?['subscription'];
    final planType = subscription is Map
        ? subscription['plan']?.toString() ?? 'none'
        : 'none';
    final tenantId = userContext?['tenant_id']?.toString();

    return DcfEntitlementService.resolve(
      tenantId: tenantId == null || tenantId.isEmpty ? 'default' : tenantId,
      planType: planType,
    );
  }

  bool _isPausedSubscription(Object? subscription) {
    if (subscription is! Map) {
      return false;
    }
    final status = subscription['status']?.toString().trim().toLowerCase();
    return status == 'paused' || status == 'pause';
  }
}
