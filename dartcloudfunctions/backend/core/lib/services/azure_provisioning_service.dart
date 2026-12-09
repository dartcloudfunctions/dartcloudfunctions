import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

class AzureDeprovisionResult {
  final bool success;
  final List<String> deletedResources;
  final String? message;
  const AzureDeprovisionResult({
    required this.success,
    required this.deletedResources,
    this.message,
  });
}

/// Provisions and deprovisions Azure Functions infrastructure in the customer's
/// resource group using Workload Identity Federation — no client secrets stored.
///
/// Resources managed per project:
///   1. Storage Account   (Functions runtime state)
///   2. Application Insights (telemetry)
///   3. App Service Plan  (Consumption Y1 — serverless billing)
///   4. Function App      (custom handler runtime)
///
/// Idempotent: re-running provisionFunctionApp on an existing deployment is safe.
class AzureProvisioningService {
  final ProjectIntegrationRepository repository;
  final http.Client httpClient;
  final AzureEntraTokenService azureTokenService;

  /// Path where kubelet injects the GKE SA token scoped to Azure.
  /// Must match the mountPath in gke_pod_spec.yaml + audience in the FIC.
  static const String _tokenPath =
      '/var/run/secrets/azure/tokens/azure-federated-token';

  // ARM API version pins — change deliberately, not automatically.
  static const _storageApi = '2023-01-01';
  static const _insightsApi = '2020-02-02';
  static const _planApi = '2023-12-01';
  static const _siteApi = '2023-12-01';
  static const _rgApi = '2024-03-01';

  AzureProvisioningService({
    required this.repository,
    required this.azureTokenService,
    http.Client? httpClient,
  }) : httpClient = httpClient ?? http.Client();

  // ── Deterministic ARM resource name helpers ────────────────────────────────

  /// Strips to lowercase alphanumeric, truncates to 16 chars.
  static String _prefix(String projectId) {
    final clean = projectId.replaceAll(RegExp(r'[^a-z0-9]'), '').toLowerCase();
    return clean.substring(0, clean.length.clamp(0, 16));
  }

  static String _fnName(String p) => 'dcf${_prefix(p)}';
  static String _saName(String p) =>
      'dcf${_prefix(p)}sa'; // max 24 chars, no hyphens
  static String _planName(String p) => 'dcf${_prefix(p)}-plan';
  static String _aiName(String p) => 'dcf${_prefix(p)}-ai';

  // ═══════════════════════════════════════════════════════════════════════════
  // Provision — creates all 4 ARM resources in the customer's RG
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>> provisionFunctionApp(String projectId) async {
    final correlationId = generateSafeUniqueIdUUID();
    ;

    _log('INFO', correlationId, projectId, 'provision.start', {
      'fnName': _fnName(projectId),
      'saName': _saName(projectId),
      'planName': _planName(projectId),
      'aiName': _aiName(projectId),
    });

    final i = await _requireConnected(projectId);
    final cfg = i.config!;
    final tenantId = cfg['tenant_id'] as String;
    final clientId = cfg['client_id'] as String;
    final subId = cfg['subscription_id'] as String;
    final rg = cfg['resource_group'] as String;

    final token = await _getToken(tenantId, clientId, correlationId, projectId);
    final location = await _getRgLocation(
      token,
      subId,
      rg,
      correlationId,
      projectId,
    );

    // ── 1. Storage Account ────────────────────────────────────────────────────
    await _put(
      token: token,
      subId: subId,
      rg: rg,
      correlationId: correlationId,
      projectId: projectId,
      label: 'Storage Account',
      type: 'Microsoft.Storage/storageAccounts',
      name: _saName(projectId),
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
        'tags': _tags(projectId, correlationId),
      },
    );

    // ── 2. Storage key (for Function App connection string) ───────────────────
    final storageKey = await _getStorageKey(
      token,
      subId,
      rg,
      _saName(projectId),
      correlationId,
      projectId,
    );
    final connStr =
        'DefaultEndpointsProtocol=https;AccountName=${_saName(projectId)};'
        'AccountKey=$storageKey;EndpointSuffix=core.windows.net';

    // ── 3. Application Insights ───────────────────────────────────────────────
    final aiResult = await _put(
      token: token,
      subId: subId,
      rg: rg,
      correlationId: correlationId,
      projectId: projectId,
      label: 'Application Insights',
      type: 'Microsoft.Insights/components',
      name: _aiName(projectId),
      api: _insightsApi,
      body: {
        'location': location,
        'kind': 'web',
        'properties': {'Application_Type': 'web', 'RetentionInDays': 30},
        'tags': _tags(projectId, correlationId),
      },
    );
    final instrKey =
        ((aiResult['properties']
                as Map<String, dynamic>?)?['InstrumentationKey']
            as String?) ??
        '';

    // ── 4. App Service Plan (Consumption Y1 — serverless) ────────────────────
    await _put(
      token: token,
      subId: subId,
      rg: rg,
      correlationId: correlationId,
      projectId: projectId,
      label: 'App Service Plan',
      type: 'Microsoft.Web/serverfarms',
      name: _planName(projectId),
      api: _planApi,
      body: {
        'location': location,
        'sku': {'name': 'Y1', 'tier': 'Dynamic'},
        'properties': {'reserved': false},
        'tags': _tags(projectId, correlationId),
      },
    );

    // ── 5. Function App ───────────────────────────────────────────────────────
    final planId =
        '/subscriptions/$subId/resourceGroups/$rg'
        '/providers/Microsoft.Web/serverfarms/${_planName(projectId)}';

    final fnResult = await _put(
      token: token,
      subId: subId,
      rg: rg,
      correlationId: correlationId,
      projectId: projectId,
      label: 'Function App',
      type: 'Microsoft.Web/sites',
      name: _fnName(projectId),
      api: _siteApi,
      body: {
        'location': location,
        'kind': 'functionapp',
        'properties': {
          'serverFarmId': planId,
          'siteConfig': {
            'appSettings': [
              {'name': 'AzureWebJobsStorage', 'value': connStr},
              {
                'name': 'WEBSITE_CONTENTAZUREFILECONNECTIONSTRING',
                'value': connStr,
              },
              {'name': 'WEBSITE_CONTENTSHARE', 'value': _fnName(projectId)},
              {'name': 'FUNCTIONS_EXTENSION_VERSION', 'value': '~4'},
              {'name': 'FUNCTIONS_WORKER_RUNTIME', 'value': 'custom'},
              {'name': 'APPINSIGHTS_INSTRUMENTATIONKEY', 'value': instrKey},
              {
                'name': 'APPLICATIONINSIGHTS_CONNECTION_STRING',
                'value': 'InstrumentationKey=$instrKey',
              },
              {'name': 'DCF_PROJECT_ID', 'value': projectId},
              {'name': 'DCF_CORRELATION_ID', 'value': correlationId},
            ],
            'http20Enabled': true,
            'minTlsVersion': '1.2',
            'ftpsState': 'Disabled',
          },
          'httpsOnly': true,
        },
        'tags': _tags(projectId, correlationId),
      },
    );

    // ── 6. Record last_successful_arm_action in the integration config ────────
    final fnProps = (fnResult['properties'] as Map<String, dynamic>?) ?? {};
    final hostname = fnProps['defaultHostName'] as String?;
    final endpoint = hostname != null ? 'https://$hostname' : null;
    final now = DateTime.now().toUtc();

    await _recordArmSuccess(projectId, {
      'last_successful_arm_action': now.toIso8601String(),
      'last_provision_at': now.toIso8601String(),
      'last_provision_correlation_id': correlationId,
      'function_app_name': _fnName(projectId),
      'function_app_url': endpoint ?? '',
      'storage_account_name': _saName(projectId),
      'app_service_plan_name': _planName(projectId),
      'app_insights_name': _aiName(projectId),
    });

    _log('INFO', correlationId, projectId, 'provision.complete', {
      'functionAppName': _fnName(projectId),
      'endpoint': endpoint,
    });

    return {
      'functionAppName': _fnName(projectId),
      'storageAccountName': _saName(projectId),
      'appServicePlanName': _planName(projectId),
      'appInsightsName': _aiName(projectId),
      'endpoint': endpoint,
      'location': location,
      'correlationId': correlationId,
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Deprovision — deletes all 4 ARM resources in reverse order
  // ═══════════════════════════════════════════════════════════════════════════

  Future<AzureDeprovisionResult> deprovisionFunctionApp(
    String projectId,
  ) async {
    final correlationId = generateSafeUniqueIdUUID();

    _log('INFO', correlationId, projectId, 'deprovision.start', {});

    try {
      final i = await _findConnected(projectId);
      if (i == null) {
        _log('WARN', correlationId, projectId, 'deprovision.noIntegration', {});
        return AzureDeprovisionResult(
          success: true,
          deletedResources: [],
          message:
              'No connected Azure integration found — nothing to deprovision.',
        );
      }

      final cfg = i.config!;
      final token = await _getToken(
        cfg['tenant_id'] as String,
        cfg['client_id'] as String,
        correlationId,
        projectId,
      );
      final subId = cfg['subscription_id'] as String;
      final rg = cfg['resource_group'] as String;

      final deleted = <String>[];

      // Delete in reverse dependency order (Function App → Plan → Insights → Storage)
      for (final r in [
        (
          label: 'Function App',
          name: _fnName(projectId),
          type: 'Microsoft.Web/sites',
          api: _siteApi,
        ),
        (
          label: 'App Service Plan',
          name: _planName(projectId),
          type: 'Microsoft.Web/serverfarms',
          api: _planApi,
        ),
        (
          label: 'App Insights',
          name: _aiName(projectId),
          type: 'Microsoft.Insights/components',
          api: _insightsApi,
        ),
        (
          label: 'Storage Account',
          name: _saName(projectId),
          type: 'Microsoft.Storage/storageAccounts',
          api: _storageApi,
        ),
      ]) {
        final ok = await _delete(
          token: token,
          subId: subId,
          rg: rg,
          correlationId: correlationId,
          projectId: projectId,
          label: r.label,
          type: r.type,
          name: r.name,
          api: r.api,
        );
        if (ok) deleted.add('${r.type}/${r.name}');
      }

      _log('INFO', correlationId, projectId, 'deprovision.complete', {
        'deletedCount': deleted.length,
        'deleted': deleted,
      });

      return AzureDeprovisionResult(success: true, deletedResources: deleted);
    } catch (e, st) {
      _log('ERROR', correlationId, projectId, 'deprovision.failed', {
        'error': e.toString(),
        'stackTrace': st.toString(),
      });
      return AzureDeprovisionResult(
        success: false,
        deletedResources: [],
        message: e.toString(),
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PRIVATE — WIF token exchange
  // ═══════════════════════════════════════════════════════════════════════════

  Future<String> _getToken(
    String tenantId,
    String clientId,
    String correlationId,
    String projectId,
  ) async {
    _log('INFO', correlationId, projectId, 'wif.tokenExchange.start', {});

    final f = File(_tokenPath);
    if (!await f.exists()) {
      throw Exception(
        'GKE projected SA token not found at "$_tokenPath". '
        'Ensure gke_pod_spec.yaml mounts a projected ServiceAccountToken '
        'with audience "api://AzureADTokenExchange".',
      );
    }

    final jwt = (await f.readAsString()).trim();

    try {
      final token = await azureTokenService.acquireArmToken(
        tenantId: tenantId,
        clientId: clientId,
        federatedToken: jwt,
      );
      _log('INFO', correlationId, projectId, 'wif.tokenExchange.success', {});
      return token;
    } catch (e) {
      _log('ERROR', correlationId, projectId, 'wif.tokenExchange.failed', {
        'error': e.toString(),
      });
      rethrow;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PRIVATE — ARM helpers
  // ═══════════════════════════════════════════════════════════════════════════

  Future<String> _getRgLocation(
    String token,
    String subId,
    String rg,
    String correlationId,
    String projectId,
  ) async {
    final res = await httpClient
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
      'CorrelationId: $correlationId',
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
    final res = await httpClient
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
      'CorrelationId: $correlationId',
    );
  }

  /// Idempotent ARM PUT — 200 or 201 are both success.
  Future<Map<String, dynamic>> _put({
    required String token,
    required String subId,
    required String rg,
    required String correlationId,
    required String projectId,
    required String label,
    required String type,
    required String name,
    required String api,
    required Map<String, dynamic> body,
  }) async {
    final operationId = generateSafeUniqueIdUUID();

    _log('INFO', correlationId, projectId, 'arm.put.start', {
      'operationId': operationId,
      'label': label,
      'name': name,
    });

    final startedAt = DateTime.now().toUtc();
    final res = await httpClient
        .put(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subId'
            '/resourceGroups/$rg/providers/$type/$name?api-version=$api',
          ),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
            'x-ms-correlation-request-id': correlationId,
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));

    final elapsedMs = DateTime.now()
        .toUtc()
        .difference(startedAt)
        .inMilliseconds;

    if (res.statusCode == 200 || res.statusCode == 201) {
      _log('INFO', correlationId, projectId, 'arm.put.success', {
        'operationId': operationId,
        'label': label,
        'httpStatus': res.statusCode,
        'elapsedMs': elapsedMs,
      });
      return jsonDecode(res.body) as Map<String, dynamic>;
    }

    final errMsg = _parseArmError(res.body, res.statusCode);
    _log('ERROR', correlationId, projectId, 'arm.put.failed', {
      'operationId': operationId,
      'label': label,
      'httpStatus': res.statusCode,
      'elapsedMs': elapsedMs,
      'error': errMsg,
    });

    if (res.statusCode == 403) {
      throw Exception(
        'ARM 403 on $label ($name): Contributor role assignment missing '
        'or not yet propagated (can take up to 5 minutes after bootstrap). '
        'CorrelationId: $correlationId',
      );
    }
    throw Exception(
      'ARM PUT $label failed (${res.statusCode}): $errMsg. '
      'CorrelationId: $correlationId',
    );
  }

  /// Best-effort ARM DELETE — 404 is treated as success (already gone).
  Future<bool> _delete({
    required String token,
    required String subId,
    required String rg,
    required String correlationId,
    required String projectId,
    required String label,
    required String type,
    required String name,
    required String api,
  }) async {
    _log('INFO', correlationId, projectId, 'arm.delete.start', {
      'label': label,
      'name': name,
    });

    try {
      final res = await httpClient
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

      // 200, 202 (async delete accepted), 204 (no content), 404 (already gone) — all OK
      _log('INFO', correlationId, projectId, 'arm.delete.done', {
        'label': label,
        'httpStatus': res.statusCode,
      });
      return res.statusCode !=
          404; // true = actually deleted, false = already gone
    } catch (e) {
      _log('WARN', correlationId, projectId, 'arm.delete.error', {
        'label': label,
        'error': e.toString(),
      });
      return false; // best-effort — don't block remaining deletes
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PRIVATE — integration config helpers
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Integration> _requireConnected(String projectId) async {
    final i = await _findConnected(projectId);
    if (i == null) {
      throw Exception(
        'No connected Azure integration for project "$projectId". '
        'Complete Azure WIF setup on the DCF Cloud Integrations page first.',
      );
    }
    return i;
  }

  Future<Integration?> _findConnected(String projectId) async {
    final list = await repository.getIntegrationsByProject(projectId);
    return list
        .where((i) => i.provider == 'azure' && i.isConnected)
        .firstOrNull;
  }

  Future<void> _recordArmSuccess(
    String projectId,
    Map<String, dynamic> fields,
  ) async {
    final list = await repository.getIntegrationsByProject(projectId);
    final azure = list.where((i) => i.provider == 'azure').firstOrNull;
    if (azure == null) return;
    await repository.updateIntegration(
      azure.copyWith(
        config: {...?azure.config, ...fields},
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PRIVATE — structured logging
  // ═══════════════════════════════════════════════════════════════════════════

  /// Emits structured JSON to stdout (INFO/WARN) or stderr (ERROR).
  /// GKE Cloud Logging ingests this and makes every key searchable.
  ///
  /// Find all log entries for one deployment:
  ///   gcloud logging read 'jsonPayload.correlationId="<uuid>"'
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
      'service': 'AzureProvisioningService',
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

  Map<String, String> _tags(String projectId, String correlationId) => {
    'managedBy': 'dcf',
    'projectId': projectId,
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

  void dispose() => httpClient.close();
}
