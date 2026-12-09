// =============================================================================
// FILE: dartcloudfunctions_core/lib/services/azure_arm_deployment_service.dart
//
// PURPOSE: This is the Azure-specific deployment implementation.
//   - Used by the async deployment API for Azure resource teardown
//   - Provisions 4 ARM resources in the customer's Azure resource group
//   - Uses Workload Identity Federation (GKE SA token) — no client secrets
//   - Logs every ARM call with a shared correlationId for full traceability
//   - Records last_successful_arm_action timestamp in the integration DB row
//
// DEPENDENCIES (in dartcloudfunctions_azure/pubspec.yaml):
//   dartcloudfunctions_core: any
//   dartcloudfunctions_infra: any
//   ds_standard_features: any  (already present — provides http.Client)
//
// NO external packages — uses only dart:io, dart:convert, dart:math
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

// ---------------------------------------------------------------------------
// Correlation ID — dart:math only, no uuid package
// Same style as generateSafeUniqueId() already in your codebase
// ---------------------------------------------------------------------------
String _cid() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rand = Random.secure();
  return List.generate(32, (_) => chars[rand.nextInt(chars.length)]).join();
}

/// Azure Functions deployment via ARM REST API + Workload Identity Federation.
///
/// ARM resources created for each function (all idempotent — safe to retry):
///   1. Storage Account   — runtime state, trigger queues
///   2. Application Insights — telemetry
///   3. App Service Plan (Consumption Y1) — serverless billing
///   4. Function App      — the actual function runtime
///
/// WIF flow (zero secrets):
///   GKE kubelet mounts short-lived SA token → exchange for ARM bearer token
///   → ARM API calls → resources created in customer's resource group
///
/// Status transitions are recorded by the async deployment runner and exposed
/// through the deployment status/events API.
class AzureArmDeploymentService {
  final ProjectIntegrationRepository _integrationRepo;
  final http.Client _http;
  final String? federatedTokenFile;

  // Path where kubelet writes the audience-scoped GKE SA token.
  // This MUST match mountPath in gke_pod_spec.yaml projected volume.
  static const _k8sTokenPath =
      '/var/run/secrets/azure/tokens/azure-federated-token';

  // Pinned ARM API versions — update deliberately, not automatically.
  static const _storageApi = '2023-01-01';
  static const _insightsApi = '2020-02-02';
  static const _planApi = '2023-12-01';
  static const _siteApi = '2023-12-01';
  static const _rgApi = '2024-03-01';

  AzureArmDeploymentService({
    required ProjectIntegrationRepository integrationRepository,
    http.Client? httpClient,
    this.federatedTokenFile,
  }) : _integrationRepo = integrationRepository,
       _http = httpClient ?? http.Client();

  // ===========================================================================
  // deploy
  // ===========================================================================

  Future<void> deploy(FunctionModel function) async {
    final correlationId = _cid();

    _log('INFO', correlationId, function.projectId, 'deploy.start', {
      'functionId': function.id,
      'functionName': function.name,
      'triggerType': function.triggerType,
      'runtime': function.runtime,
      'tenantId': function.tenantId,
    });

    try {
      // 1. Load Azure integration config from DB
      final cfg = await _requireAzureConfig(function.projectId, correlationId);

      final tenantId = cfg['tenant_id'] as String;
      final clientId = cfg['client_id'] as String;
      final subId = cfg['subscription_id'] as String;
      final rg = cfg['resource_group'] as String;

      // 2. WIF: exchange GKE SA token for ARM bearer token (no secrets)
      final token = await _getArmToken(
        tenantId,
        clientId,
        correlationId,
        function.projectId,
      );

      // 3. Get customer's resource group location (all resources must match)
      final location = await _getRgLocation(
        token,
        subId,
        rg,
        correlationId,
        function.projectId,
      );

      // 4. Deterministic ARM names from function ID (stable across retries)
      final names = _ArmNames(function);

      // ── 4a. Storage Account ────────────────────────────────────────────────
      await _armPut(
        correlationId: correlationId,
        projectId: function.projectId,
        label: 'Storage Account',
        token: token,
        subId: subId,
        rg: rg,
        type: 'Microsoft.Storage/storageAccounts',
        name: names.storage,
        api: _storageApi,
        body: {
          'location': location,
          'sku': {'name': 'Standard_LRS'},
          'kind': 'StorageV2',
          'properties': {
            'supportsHttpsTrafficOnly': true,
            'minimumTlsVersion': 'TLS1_2',
            'allowBlobPublicAccess': false,
          },
          'tags': _tags(function, correlationId),
        },
      );

      final storageKey = await _getStorageKey(
        token,
        subId,
        rg,
        names.storage,
        correlationId,
        function.projectId,
      );
      final connStr =
          'DefaultEndpointsProtocol=https;AccountName=${names.storage};'
          'AccountKey=$storageKey;EndpointSuffix=core.windows.net';

      // ── 4b. Application Insights ───────────────────────────────────────────
      final aiResult = await _armPut(
        correlationId: correlationId,
        projectId: function.projectId,
        label: 'Application Insights',
        token: token,
        subId: subId,
        rg: rg,
        type: 'Microsoft.Insights/components',
        name: names.insights,
        api: _insightsApi,
        body: {
          'location': location,
          'kind': 'web',
          'properties': {'Application_Type': 'web', 'RetentionInDays': 30},
          'tags': _tags(function, correlationId),
        },
      );
      final instrKey =
          ((aiResult['properties']
                  as Map<String, dynamic>?)?['InstrumentationKey']
              as String?) ??
          '';

      // ── 4c. App Service Plan (Consumption Y1 — pay-per-use) ───────────────
      await _armPut(
        correlationId: correlationId,
        projectId: function.projectId,
        label: 'App Service Plan',
        token: token,
        subId: subId,
        rg: rg,
        type: 'Microsoft.Web/serverfarms',
        name: names.plan,
        api: _planApi,
        body: {
          'location': location,
          'sku': {'name': 'Y1', 'tier': 'Dynamic'},
          'properties': {'reserved': false},
          'tags': _tags(function, correlationId),
        },
      );

      // ── 4d. Function App ───────────────────────────────────────────────────
      final planId =
          '/subscriptions/$subId/resourceGroups/$rg'
          '/providers/Microsoft.Web/serverfarms/${names.plan}';

      final fnResult = await _armPut(
        correlationId: correlationId,
        projectId: function.projectId,
        label: 'Function App',
        token: token,
        subId: subId,
        rg: rg,
        type: 'Microsoft.Web/sites',
        name: names.app,
        api: _siteApi,
        body: {
          'location': location,
          'kind': 'functionapp',
          'properties': {
            'serverFarmId': planId,
            'siteConfig': {
              'appSettings': [
                // Runtime
                {'name': 'AzureWebJobsStorage', 'value': connStr},
                {
                  'name': 'WEBSITE_CONTENTAZUREFILECONNECTIONSTRING',
                  'value': connStr,
                },
                {'name': 'WEBSITE_CONTENTSHARE', 'value': names.app},
                {'name': 'FUNCTIONS_EXTENSION_VERSION', 'value': '~4'},
                {'name': 'FUNCTIONS_WORKER_RUNTIME', 'value': 'custom'},
                // Observability
                {'name': 'APPINSIGHTS_INSTRUMENTATIONKEY', 'value': instrKey},
                {
                  'name': 'APPLICATIONINSIGHTS_CONNECTION_STRING',
                  'value': 'InstrumentationKey=$instrKey',
                },
                // DCF identity — readable inside the Function App
                {'name': 'DCF_FUNCTION_ID', 'value': function.id},
                {'name': 'DCF_FUNCTION_NAME', 'value': function.name},
                {'name': 'DCF_PROJECT_ID', 'value': function.projectId},
                {'name': 'DCF_TENANT_ID', 'value': function.tenantId},
                {'name': 'DCF_CORRELATION_ID', 'value': correlationId},
                if (function.triggerType != null)
                  {'name': 'DCF_TRIGGER_TYPE', 'value': function.triggerType!},
                if (function.runtime != null)
                  {'name': 'DCF_RUNTIME', 'value': function.runtime!},
              ],
              'http20Enabled': true,
              'minTlsVersion': '1.2',
              'ftpsState': 'Disabled',
            },
            'httpsOnly': true,
          },
          'tags': _tags(function, correlationId),
        },
      );

      // ── 5. Record last_successful_arm_action in the integration DB row ─────
      // This is what GET /functions/status reads — zero live ARM calls needed.
      final fnProps = (fnResult['properties'] as Map<String, dynamic>?) ?? {};
      final hostname = fnProps['defaultHostName'] as String?;
      final now = DateTime.now().toUtc();

      await _recordArmSuccess(function.projectId, {
        'last_successful_arm_action': now.toIso8601String(),
        'last_function_deploy_at': now.toIso8601String(),
        'last_deploy_correlation_id': correlationId,
        'last_deploy_function_id': function.id,
        'last_deploy_function_app_name': names.app,
        'last_deploy_function_app_url': hostname != null
            ? 'https://$hostname'
            : '',
        'last_deploy_storage_account': names.storage,
      });

      _log('INFO', correlationId, function.projectId, 'deploy.complete', {
        'functionId': function.id,
        'functionAppName': names.app,
        'endpoint': hostname != null ? 'https://$hostname' : null,
      });

      // Status is recorded by the async deployment runner.
    } catch (e, st) {
      _log('ERROR', correlationId, function.projectId, 'deploy.failed', {
        'functionId': function.id,
        'error': e.toString(),
        'stackTrace': st.toString(),
      });
      rethrow; // FunctionService.deployFunction() catches → sets build_failed
    }
  }

  // ===========================================================================
  // destroy — called when function is deleted
  // ===========================================================================

  Future<void> destroy(FunctionModel function) async {
    final correlationId = _cid();

    _log('INFO', correlationId, function.projectId, 'destroy.start', {
      'functionId': function.id,
    });

    try {
      final cfg = await _requireAzureConfig(function.projectId, correlationId);
      final token = await _getArmToken(
        cfg['tenant_id'] as String,
        cfg['client_id'] as String,
        correlationId,
        function.projectId,
      );
      final subId = cfg['subscription_id'] as String;
      final rg = cfg['resource_group'] as String;
      final names = _ArmNames(function);

      // Delete in reverse dependency order.
      // _armDelete is best-effort: 404 is logged, not thrown.
      for (final r in [
        (
          label: 'Function App',
          name: names.app,
          type: 'Microsoft.Web/sites',
          api: _siteApi,
        ),
        (
          label: 'App Service Plan',
          name: names.plan,
          type: 'Microsoft.Web/serverfarms',
          api: _planApi,
        ),
        (
          label: 'App Insights',
          name: names.insights,
          type: 'Microsoft.Insights/components',
          api: _insightsApi,
        ),
        (
          label: 'Storage Account',
          name: names.storage,
          type: 'Microsoft.Storage/storageAccounts',
          api: _storageApi,
        ),
      ]) {
        await _armDelete(
          correlationId: correlationId,
          projectId: function.projectId,
          label: r.label,
          token: token,
          subId: subId,
          rg: rg,
          type: r.type,
          name: r.name,
          api: r.api,
        );
      }

      _log('INFO', correlationId, function.projectId, 'destroy.complete', {
        'functionId': function.id,
      });
    } catch (e, st) {
      _log('ERROR', correlationId, function.projectId, 'destroy.failed', {
        'functionId': function.id,
        'error': e.toString(),
        'stackTrace': st.toString(),
      });
      rethrow;
    }
  }

  // ===========================================================================
  // getStatus — polls ARM for live Function App state
  // ===========================================================================

  Future<Map<String, dynamic>?> getStatus(FunctionModel function) async {
    final correlationId = _cid();
    try {
      final cfg = await _getAzureConfig(function.projectId);
      if (cfg == null) return null;

      final token = await _getArmToken(
        cfg['tenant_id'] as String,
        cfg['client_id'] as String,
        correlationId,
        function.projectId,
      );
      final subId = cfg['subscription_id'] as String;
      final rg = cfg['resource_group'] as String;
      final names = _ArmNames(function);

      final res = await _http
          .get(
            Uri.parse(
              'https://management.azure.com/subscriptions/$subId'
              '/resourceGroups/$rg/providers/Microsoft.Web/sites/${names.app}'
              '?api-version=$_siteApi',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'x-ms-correlation-request-id': correlationId,
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 404 || res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final props = (body['properties'] as Map<String, dynamic>?) ?? {};
      final state = props['state'] as String? ?? 'Unknown';
      final hostname = props['defaultHostName'] as String?;

      return {
        'healthy': state == 'Running',
        'providerStatus': state,
        'endpoint': hostname != null ? 'https://$hostname' : null,
        'lastCheckedAt': DateTime.now().toUtc().toIso8601String(),
        'correlationId': correlationId,
      };
    } catch (_) {
      return null; // Best-effort — never throw from a status poll
    }
  }

  // ===========================================================================
  // PRIVATE — ARM PUT (create/update resource — idempotent)
  // ===========================================================================

  Future<Map<String, dynamic>> _armPut({
    required String correlationId,
    required String projectId,
    required String label,
    required String token,
    required String subId,
    required String rg,
    required String type,
    required String name,
    required String api,
    required Map<String, dynamic> body,
  }) async {
    final opId = _cid().substring(0, 8);
    final startedAt = DateTime.now().toUtc();

    _log('INFO', correlationId, projectId, 'arm.put.start', {
      'opId': opId,
      'label': label,
      'type': type,
      'name': name,
    });

    try {
      final res = await _http
          .put(
            Uri.parse(
              'https://management.azure.com/subscriptions/$subId'
              '/resourceGroups/$rg/providers/$type/$name?api-version=$api',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              // Forwarded to Azure — appears in their Activity Log under this ID
              'x-ms-correlation-request-id': correlationId,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 90));

      final ms = DateTime.now().toUtc().difference(startedAt).inMilliseconds;

      if (res.statusCode == 200 || res.statusCode == 201) {
        _log('INFO', correlationId, projectId, 'arm.put.success', {
          'opId': opId,
          'label': label,
          'httpStatus': res.statusCode,
          'elapsedMs': ms,
        });
        return jsonDecode(res.body) as Map<String, dynamic>;
      }

      final errMsg = _parseArmError(res.body, res.statusCode);
      _log('ERROR', correlationId, projectId, 'arm.put.failed', {
        'opId': opId,
        'label': label,
        'httpStatus': res.statusCode,
        'elapsedMs': ms,
        'error': errMsg,
      });

      if (res.statusCode == 403) {
        throw Exception(
          'ARM 403 on "$label": Contributor role assignment is missing '
          'or has not propagated yet (can take up to 5 minutes after '
          'running bootstrap_arm.json). correlationId: $correlationId',
        );
      }
      throw Exception(
        'ARM PUT "$label" failed (${res.statusCode}): $errMsg. '
        'correlationId: $correlationId',
      );
    } on TimeoutException {
      throw Exception(
        'ARM PUT "$label" timed out after 90s. correlationId: $correlationId',
      );
    }
  }

  // ===========================================================================
  // PRIVATE — ARM DELETE (best-effort)
  // ===========================================================================

  Future<void> _armDelete({
    required String correlationId,
    required String projectId,
    required String label,
    required String token,
    required String subId,
    required String rg,
    required String type,
    required String name,
    required String api,
  }) async {
    _log('INFO', correlationId, projectId, 'arm.delete.start', {
      'label': label,
      'name': name,
    });
    try {
      final res = await _http
          .delete(
            Uri.parse(
              'https://management.azure.com/subscriptions/$subId'
              '/resourceGroups/$rg/providers/$type/$name?api-version=$api',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'x-ms-correlation-request-id': correlationId,
            },
          )
          .timeout(const Duration(seconds: 90));

      // 200/202/204 = success, 404 = already gone — all acceptable
      _log('INFO', correlationId, projectId, 'arm.delete.done', {
        'label': label,
        'httpStatus': res.statusCode,
      });
    } catch (e) {
      // Best-effort: log but don't block deletion of remaining resources
      _log('WARN', correlationId, projectId, 'arm.delete.error', {
        'label': label,
        'error': e.toString(),
      });
    }
  }

  // ===========================================================================
  // PRIVATE — WIF token exchange
  // ===========================================================================

  Future<String> _getArmToken(
    String tenantId,
    String clientId,
    String correlationId,
    String projectId,
  ) async {
    _log('INFO', correlationId, projectId, 'wif.tokenExchange.start', {});

    try {
      final jwt = await _readK8sToken();

      final res = await _http
          .post(
            Uri.parse(
              'https://login.microsoftonline.com/$tenantId/oauth2/v2.0/token',
            ),
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: {
              'client_id': clientId,
              'scope': 'https://management.azure.com/.default',
              'grant_type': 'client_credentials',
              'client_assertion_type':
                  'urn:ietf:params:oauth:client-assertion-type:jwt-bearer',
              'client_assertion': jwt,
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        _log('INFO', correlationId, projectId, 'wif.tokenExchange.success', {});
        return (jsonDecode(res.body) as Map<String, dynamic>)['access_token']
            as String;
      }

      final err = _parseArmError(res.body, res.statusCode);
      _log('ERROR', correlationId, projectId, 'wif.tokenExchange.failed', {
        'httpStatus': res.statusCode,
        'error': err,
      });

      if (err.contains('AADSTS700016')) {
        throw Exception(
          'Enterprise app not found in tenant "$tenantId". '
          'The customer must re-run bootstrap_arm.json.',
        );
      }
      if (err.toLowerCase().contains('federated') ||
          err.toLowerCase().contains('assertion')) {
        throw Exception(
          'WIF mismatch — issuer, subject, or audience in the Federated '
          'Identity Credential does not match the GKE SA token '
          '(values are case-sensitive). correlationId: $correlationId',
        );
      }
      throw Exception('WIF token exchange failed (${res.statusCode}): $err');
    } on TimeoutException {
      throw Exception(
        'WIF token exchange timed out after 15s. correlationId: $correlationId',
      );
    }
  }

  // ===========================================================================
  // PRIVATE — ARM utility calls
  // ===========================================================================

  Future<String> _getRgLocation(
    String token,
    String subId,
    String rg,
    String correlationId,
    String projectId,
  ) async {
    final res = await _http
        .get(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subId'
            '/resourcegroups/$rg?api-version=$_rgApi',
          ),
          headers: {
            'Authorization': 'Bearer $token',
            'x-ms-correlation-request-id': correlationId,
          },
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode == 200) {
      return (jsonDecode(res.body) as Map<String, dynamic>)['location']
          as String;
    }
    throw Exception(
      'Cannot read resource group "$rg" location (${res.statusCode}). '
      'correlationId: $correlationId',
    );
  }

  Future<String> _getStorageKey(
    String token,
    String subId,
    String rg,
    String accountName,
    String correlationId,
    String projectId,
  ) async {
    final res = await _http
        .post(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subId'
            '/resourceGroups/$rg/providers/Microsoft.Storage'
            '/storageAccounts/$accountName/listKeys?api-version=$_storageApi',
          ),
          headers: {
            'Authorization': 'Bearer $token',
            'x-ms-correlation-request-id': correlationId,
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 200) {
      final keys =
          (jsonDecode(res.body) as Map<String, dynamic>)['keys'] as List? ?? [];
      if (keys.isNotEmpty) {
        return (keys.first as Map<String, dynamic>)['value'] as String;
      }
    }
    throw Exception(
      'Failed to get storage account key (${res.statusCode}). '
      'correlationId: $correlationId',
    );
  }

  Future<String> _readK8sToken() async {
    final configuredTokenPath = _resolvedFederatedTokenFilePath();
    final f = File(configuredTokenPath);
    if (!await f.exists()) {
      throw Exception(
        'Azure authentication setup missing in runner environment. '
        'Federated token file not found at "$configuredTokenPath". '
        'Ensure the runner pod mounts the projected ServiceAccountToken '
        'or set AZURE_FEDERATED_TOKEN_FILE to the mounted token path. '
        'DevOps reference: gke_pod_spec.yaml.',
      );
    }
    return (await f.readAsString()).trim();
  }

  String _resolvedFederatedTokenFilePath() {
    final overridePath = federatedTokenFile?.trim() ?? '';
    if (overridePath.isNotEmpty) {
      return overridePath;
    }

    final envPath = (Platform.environment['AZURE_FEDERATED_TOKEN_FILE'] ?? '')
        .trim();
    if (envPath.isNotEmpty) {
      return envPath;
    }

    return _k8sTokenPath;
  }

  // ===========================================================================
  // PRIVATE — integration config DB helpers
  // ===========================================================================

  Future<Map<String, dynamic>> _requireAzureConfig(
    String projectId,
    String correlationId,
  ) async {
    final cfg = await _getAzureConfig(projectId);
    if (cfg == null) {
      _log('ERROR', correlationId, projectId, 'integration.notFound', {});
      throw Exception(
        'No connected Azure integration for project "$projectId". '
        'Customer must complete Azure setup in the DCF Cloud Integrations page first.',
      );
    }
    return cfg;
  }

  Future<Map<String, dynamic>?> _getAzureConfig(String projectId) async {
    final list = await _integrationRepo.getIntegrationsByProject(projectId);
    final azure = list
        .where((i) => i.provider == 'azure' && i.isConnected)
        .firstOrNull;
    return azure?.config;
  }

  /// Merges [fields] into the existing Azure integration config row.
  /// This is what drives the "last successful ARM action" timestamp.
  Future<void> _recordArmSuccess(
    String projectId,
    Map<String, dynamic> fields,
  ) async {
    final list = await _integrationRepo.getIntegrationsByProject(projectId);
    final azure = list.where((i) => i.provider == 'azure').firstOrNull;
    if (azure == null) return;

    await _integrationRepo.updateIntegration(
      azure.copyWith(
        config: {...?azure.config, ...fields},
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ===========================================================================
  // PRIVATE — structured logging
  // ===========================================================================

  /// Writes structured JSON to stdout (INFO/WARN) or stderr (ERROR).
  /// GKE Cloud Logging ingests this automatically — every field is searchable.
  ///
  /// To trace an entire deployment:
  ///   gcloud logging read 'jsonPayload.correlationId="<id>"'
  ///
  /// To find all ARM failures across all deployments:
  ///   gcloud logging read 'jsonPayload.event="arm.put.failed"'
  void _log(
    String severity,
    String correlationId,
    String projectId,
    String event,
    Map<String, dynamic> data,
  ) {
    final entry = jsonEncode({
      'severity': severity,
      'correlationId': correlationId,
      'projectId': projectId,
      'service': 'AzureArmDeploymentService',
      'event': event,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      ...data,
    });
    if (severity == 'ERROR') {
      stderr.writeln(entry);
    } else {
      stdout.writeln(entry);
    }
  }

  // ===========================================================================
  // PRIVATE — utilities
  // ===========================================================================

  Map<String, String> _tags(FunctionModel fn, String correlationId) => {
    'managedBy': 'dcf',
    'projectId': fn.projectId,
    'tenantId': fn.tenantId,
    'functionId': fn.id,
    'functionName': fn.name,
    'correlationId': correlationId,
  };

  String _parseArmError(String body, int status) {
    try {
      final d = jsonDecode(body) as Map<String, dynamic>;
      final e = d['error'] as Map<String, dynamic>?;
      return e?['message'] as String? ?? body;
    } catch (_) {
      return 'HTTP $status';
    }
  }

  void dispose() => _http.close();
}

// ---------------------------------------------------------------------------
// ARM resource name helper
// Generates deterministic, ARM-safe names from the function ID.
// Using function.id (not name) means names are stable even if the user renames.
//
// ARM naming rules:
//   Storage accounts: max 24 chars, lowercase alphanumeric only (no hyphens)
//   All others:       hyphens allowed, max ~80 chars
// ---------------------------------------------------------------------------
class _ArmNames {
  final String storage; // e.g. dcf1a2b3c4d5e6f7sa
  final String insights; // e.g. dcf-1a2b3c4d5e6f7-ai
  final String plan; // e.g. dcf-1a2b3c4d5e6f7-plan
  final String app; // e.g. dcf-1a2b3c4d5e6f7

  _ArmNames._({
    required this.storage,
    required this.insights,
    required this.plan,
    required this.app,
  });

  factory _ArmNames(FunctionModel fn) {
    final raw = fn.id.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
    final p = raw.substring(0, raw.length.clamp(0, 16));

    return _ArmNames._(
      storage: 'dcf${p}sa', // no hyphens — storage account rule
      insights: 'dcf-$p-ai',
      plan: 'dcf-$p-plan',
      app: 'dcf-$p',
    );
  }
}
