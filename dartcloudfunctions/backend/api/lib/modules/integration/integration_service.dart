import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/integration/aws_oidc_credentials.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_impersonation_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_wif_remediation.dart';
import 'package:dartcloudfunctions_api/modules/integration/azure_wif_portal_url.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_validator.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/azure_provisioning_service.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

// ── Result types ──────────────────────────────────────────────────────────────

class BucketCheckResult {
  final bool exists;
  final bool accessible;
  final String? region;
  final String? message;
  const BucketCheckResult({
    required this.exists,
    required this.accessible,
    this.region,
    this.message,
  });
  Map<String, dynamic> toJson() => {
    'exists': exists,
    'accessible': accessible,
    if (region != null) 'region': region,
    if (message != null) 'message': message,
  };
}

class _AzureStorageAccountCandidate {
  final String name;
  final String? location;

  const _AzureStorageAccountCandidate({required this.name, this.location});
}

class _AzureContainerCheckDetails {
  final BucketCheckResult result;
  final String? storageAccountName;

  const _AzureContainerCheckDetails({
    required this.result,
    this.storageAccountName,
  });
}

class BucketConfigSummary {
  final bool configured;
  final String? bucketName;
  final String? storageAccountName;
  final String? region;
  final String? artifactRepository;
  final String? runtimeTarget;
  final String? serviceName;
  final String? namespace;
  final String? codebuildProject;
  final String? roleArn;
  final String? ecrRepositoryUri;
  final String? lambdaExecutionRoleArn;

  const BucketConfigSummary({
    required this.configured,
    this.bucketName,
    this.storageAccountName,
    this.region,
    this.artifactRepository,
    this.runtimeTarget,
    this.serviceName,
    this.namespace,
    this.codebuildProject,
    this.roleArn,
    this.ecrRepositoryUri,
    this.lambdaExecutionRoleArn,
  });

  Map<String, dynamic> toJson() => {
    'configured': configured,
    if (bucketName != null) 'bucketName': bucketName,
    if (storageAccountName != null) 'storageAccountName': storageAccountName,
    if (region != null) 'region': region,
    if (artifactRepository != null) 'artifactRepository': artifactRepository,
    if (runtimeTarget != null) 'runtimeTarget': runtimeTarget,
    if (serviceName != null) 'serviceName': serviceName,
    if (namespace != null) 'namespace': namespace,
    if (codebuildProject != null) 'codebuildProject': codebuildProject,
    if (roleArn != null) 'roleArn': roleArn,
    if (ecrRepositoryUri != null) 'ecrRepositoryUri': ecrRepositoryUri,
    if (lambdaExecutionRoleArn != null)
      'lambdaExecutionRoleArn': lambdaExecutionRoleArn,
  };
}

// ── Azure WIF onboarding result ───────────────────────────────────────────────

class AwsIntegrationConfigSummary {
  final bool configured;
  final String? bucketName;
  final String? region;
  final String? roleArn;
  final String? codebuildProject;
  final String? ecrRepositoryUri;
  final String? lambdaExecutionRoleArn;

  const AwsIntegrationConfigSummary({
    required this.configured,
    this.bucketName,
    this.region,
    this.roleArn,
    this.codebuildProject,
    this.ecrRepositoryUri,
    this.lambdaExecutionRoleArn,
  });

  Map<String, dynamic> toJson() => {
    'configured': configured,
    if (bucketName != null) 'bucketName': bucketName,
    if (region != null) 'region': region,
    if (roleArn != null) 'roleArn': roleArn,
    if (codebuildProject != null) 'codebuildProject': codebuildProject,
    if (ecrRepositoryUri != null) 'ecrRepositoryUri': ecrRepositoryUri,
    if (lambdaExecutionRoleArn != null)
      'lambdaExecutionRoleArn': lambdaExecutionRoleArn,
  };
}

class AzureWifRegisterResult {
  final Integration integration;
  final String dcfCorrelationId;
  final String portalUrl;
  final String templateUrl;

  /// Values the frontend should display for the Azure deployment form.
  final Map<String, String> armParameters;

  const AzureWifRegisterResult({
    required this.integration,
    required this.dcfCorrelationId,
    required this.portalUrl,
    required this.templateUrl,
    required this.armParameters,
  });
}

class AzureWifVerifyResult {
  final Integration integration;
  final String? spObjectId;
  final String subscriptionId;
  final String resourceGroup;
  final String? lastSuccessfulAction;

  const AzureWifVerifyResult({
    required this.integration,
    this.spObjectId,
    required this.subscriptionId,
    required this.resourceGroup,
    this.lastSuccessfulAction,
  });
}

class AzureResourceVerificationResult {
  final Integration integration;
  final bool resourcesReady;
  final Map<String, bool> resources;
  final Map<String, List<String>> resourceNames;

  const AzureResourceVerificationResult({
    required this.integration,
    required this.resourcesReady,
    required this.resources,
    required this.resourceNames,
  });
}

class AzureResourcesTemplateResult {
  final Integration integration;
  final String location;
  final String portalUrl;
  final String templateUrl;

  const AzureResourcesTemplateResult({
    required this.integration,
    required this.location,
    required this.portalUrl,
    required this.templateUrl,
  });
}

// ─────────────────────────────────────────────────────────────────────────────

class IntegrationService {
  final ProjectIntegrationRepository repository;
  final CredentialEncryption encryption;
  final AzureProvisioningService azureProvisioning;
  final AzureEntraTokenService azureTokenService;
  final http.Client httpClient;
  final GcpImpersonationService _gcpImpersonationService;
  final AwsOidcCredentialProvider _awsOidcCredentialProvider;
  static const String _defaultGkeOidcIssuer =
      'https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new';
  static const String _defaultGkeServiceAccountSubject =
      'system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod';

  IntegrationService({
    required this.repository,
    required this.encryption,
    required this.azureProvisioning,
    required this.azureTokenService,
    http.Client? httpClient,
    GcpImpersonationService? gcpImpersonationService,
    AwsOidcCredentialProvider? awsOidcCredentialProvider,
  }) : httpClient = httpClient ?? http.Client(),
       _gcpImpersonationService =
           gcpImpersonationService ??
           GcpImpersonationService(httpClient: httpClient),
       _awsOidcCredentialProvider =
           awsOidcCredentialProvider ??
           AwsOidcCredentialProvider(httpClient: httpClient);

  // ═══════════════════════════════════════════════════════════════════════════
  // Route dispatch
  // ═══════════════════════════════════════════════════════════════════════════

  Future<dynamic> integrateProject(
    String projectId,
    String provider,
    Map<String, dynamic> body,
  ) async {
    switch (provider.toLowerCase()) {
      case 'gcp':
        throw ArgumentError(
          'Legacy GCP key-based integrations are disabled. '
          'Use POST /api/v1/projects/$projectId/integrations/gcp/wif/connect '
          'and POST /api/v1/projects/$projectId/integrations/gcp/wif/verify.',
        );
      case 'aws':
        throw ArgumentError(
          'Legacy AWS static access key integrations are disabled. '
          'Use GET /api/v1/projects/$projectId/integrations/aws/oidc/setup-commands '
          'and POST /api/v1/projects/$projectId/integrations/aws/oidc/verify.',
        );
      case 'azure':
        return handleAzureIntegration(projectId, body);
      default:
        throw ArgumentError('Unsupported provider: $provider');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // GCP
  // ═══════════════════════════════════════════════════════════════════════════

  // ═══════════════════════════════════════════════════════════════════════════
  // GCP — Workload Identity Federation (no service account key)
  //
  // The customer provides:
  //   gcpProjectId                 — their GCP project ID
  //   serviceAccountEmail          — the customer-owned target service account
  //                                  that DCF will impersonate
  //   workloadIdentityProjectNumber/workloadIdentityPool/workloadIdentityProvider
  //                                — the customer-owned WIF provider that
  //                                  trusts the DCF runtime identity
  //
  // After connect, the operator must run the returned setup command:
  //   gcloud iam service-accounts add-iam-policy-binding \
  //     <serviceAccountEmail> \
  //     --role roles/iam.workloadIdentityUser \
  //     --member "principal://iam.googleapis.com/projects/<PROJECT_NUMBER>/locations/global/workloadIdentityPools/<POOL>/subject/<KSA_SUBJECT>"
  // ═══════════════════════════════════════════════════════════════════════════

  /// Step 1 — Store GCP WIF integration in pending_verification state.
  /// No credentials are stored — just the project ID and SA email.
  Future<Integration> handleGcpWifConnect(
    String projectId,
    Map<String, dynamic> body,
  ) async {
    IntegrationValidator.validateGcpWifInput(body);

    final gcpProjectId = (body['gcpProjectId'] as String).trim();
    final serviceAccountEmail = (body['serviceAccountEmail'] as String).trim();
    final workloadIdentity = resolveGcpWorkloadIdentitySettings(source: body);

    final existing = await findIntegration(projectId, 'gcp');
    final now = DateTime.now().toUtc();
    final nextConfig = {
      ...?existing?.config,
      'project_id': gcpProjectId,
      'service_account_email': serviceAccountEmail,
      'auth_type': 'workload_identity_federation',
      ...workloadIdentity.toConfigJson(),
    };

    if (existing != null) {
      return repository.updateIntegration(
        existing.copyWith(
          accountIdentifier: serviceAccountEmail,
          config: nextConfig,
          status: 'pending_verification',
          updatedAt: now,
        ),
      );
    }

    return repository.createIntegration(
      Integration(
        projectId: projectId,
        provider: 'gcp',
        accountIdentifier: serviceAccountEmail,
        config: nextConfig,
        status: 'pending_verification',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  GcpWifSetupInstruction buildGcpWifSetupInstructionFromBody(
    Map<String, dynamic> body,
  ) {
    final serviceAccountEmail = (body['serviceAccountEmail'] as String).trim();
    final workloadIdentity = resolveGcpWorkloadIdentitySettings(source: body);
    return buildGcpWifSetupInstruction(
      serviceAccountEmail: serviceAccountEmail,
      workloadIdentity: workloadIdentity,
      subject: _resolveGkeServiceAccountSubject(),
    );
  }

  /// Step 2 — Verify the Workload Identity binding works.
  ///
  /// Reads the GKE projected SA token, exchanges it for a GCP access token
  /// impersonating the customer's SA, and calls cloudresourcemanager to verify
  /// the project exists and is accessible.
  Future<Integration> verifyGcpWifConnection(
    String projectId,
    Map<String, dynamic> body,
  ) async {
    IntegrationValidator.validateGcpWifInput(body);

    final gcpProjectId = (body['gcpProjectId'] as String).trim();
    final serviceAccountEmail = (body['serviceAccountEmail'] as String).trim();
    final workloadIdentity = resolveGcpWorkloadIdentitySettings(source: body);
    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: body,
        );

    // 3. Verify the GCP project is accessible
    final res = await httpClient.get(
      Uri.parse(
        'https://cloudresourcemanager.googleapis.com/v1/projects/$gcpProjectId',
      ),
      headers: {'Authorization': 'Bearer ${accessToken.accessToken}'},
    );

    if (res.statusCode == 403) {
      throw Exception(
        'GCP Workload Identity binding verified but the service account '
        'lacks resourcemanager.projects.get permission on project "$gcpProjectId". '
        'Grant the service account at least Viewer role.',
      );
    }
    if (res.statusCode == 404) {
      throw Exception('GCP project "$gcpProjectId" not found.');
    }
    if (res.statusCode != 200) {
      throw Exception(
        'GCP project verification failed: ${res.statusCode} ${res.body}',
      );
    }

    // 4. Update integration to connected
    final gcpExisting = await findIntegration(projectId, 'gcp');
    final now = DateTime.now().toUtc();
    final nextConfig = {
      ...?gcpExisting?.config,
      'project_id': gcpProjectId,
      'service_account_email': serviceAccountEmail,
      'auth_type': 'workload_identity_federation',
      ...workloadIdentity.toConfigJson(),
      'verified_at': now.toIso8601String(),
    };

    if (gcpExisting != null) {
      return repository.updateIntegration(
        gcpExisting.copyWith(
          accountIdentifier: serviceAccountEmail,
          config: nextConfig,
          status: 'connected',
          updatedAt: now,
        ),
      );
    }

    return repository.createIntegration(
      Integration(
        projectId: projectId,
        provider: 'gcp',
        accountIdentifier: serviceAccountEmail,
        config: nextConfig,
        status: 'connected',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<GcpImpersonationDiagnosticResult> diagnoseGcpWifConnection(
    String _projectId,
    Map<String, dynamic> body,
  ) {
    return _gcpImpersonationService.runDiagnostic(
      gcpProjectId: (body['gcpProjectId'] as String).trim(),
      serviceAccountEmail: (body['serviceAccountEmail'] as String).trim(),
      workloadIdentitySource: body,
      bucketName: body['bucketName']?.toString(),
      includeBucketList:
          body['includeBucketList'] == true ||
          body['includeBucketList']?.toString().toLowerCase() == 'true',
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // AWS
  // ═══════════════════════════════════════════════════════════════════════════

  // ═══════════════════════════════════════════════════════════════════════════
  // Azure — entry point (legacy secret OR WIF)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Integration> handleAzureIntegration(
    String projectId,
    Map<String, dynamic> body,
  ) async {
    IntegrationValidator.validateAzureInput(body);
    final tenantId = body['tenantId'] as String;

    final hasSecret =
        body['clientId'] != null &&
        body['clientId'].toString().isNotEmpty &&
        body['clientSecret'] != null &&
        body['clientSecret'].toString().isNotEmpty;

    if (hasSecret) {
      return _handleAzureLegacySecret(projectId, tenantId, body);
    }
    return _handleAzureWif(projectId, tenantId, body);
  }

  // ── Legacy: client secret ──────────────────────────────────────────────────

  Future<Integration> _handleAzureLegacySecret(
    String projectId,
    String tenantId,
    Map<String, dynamic> body,
  ) async {
    final clientId = body['clientId'] as String;
    final clientSecret = body['clientSecret'] as String;

    final token = await _azureTokenWithSecret(tenantId, clientId, clientSecret);
    final subId = await _getAzureSubscriptionId(token);

    return repository.createIntegration(
      Integration(
        projectId: projectId,
        provider: 'azure',
        accountIdentifier: subId,
        config: {
          'tenant_id': tenantId,
          'client_id': clientId,
          'encrypted_secret': encryption.encrypt(clientSecret),
          'auth_type': 'client_secret',
        },
        status: 'connected',
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ── WIF: workload identity federation ─────────────────────────────────────

  Future<Integration> _handleAzureWif(
    String projectId,
    String tenantId,
    Map<String, dynamic> body,
  ) async {
    final subscriptionId = body['subscriptionId'] as String;
    final resourceGroup = body['resourceGroup'] as String;
    final spObjectId = body['servicePrincipalObjectId'] as String?;
    final clientId = _resolveAzureClientId(body);
    final federatedToken = await _resolveFederatedToken(body);

    final token = await _azureTokenWithFederated(
      tenantId,
      clientId,
      federatedToken,
    );
    await _verifyAzureResourceGroup(token, subscriptionId, resourceGroup);

    return repository.createIntegration(
      Integration(
        projectId: projectId,
        provider: 'azure',
        accountIdentifier: subscriptionId,
        config: {
          'tenant_id': tenantId,
          'subscription_id': subscriptionId,
          'resource_group': resourceGroup,
          'service_principal_object_id': spObjectId,
          'client_id': clientId,
          'auth_type': 'workload_identity_federation',
        },
        status: 'connected',
        createdAt: DateTime.now().toUtc(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Azure WIF Two-Step Onboarding
  //
  // Step 1 — registerAzureWif():
  //   Customer has clicked "Connect Azure" in the DCF UI.
  //   We generate a dcfCorrelationId GUID and store a pending_verification row.
  //   We return the Azure Portal URL using DCF's public tokenized bootstrap
  //   template so Microsoft can fetch a server-rendered template with the
  //   per-register defaults already injected.
  //   We also return that tokenized template URL directly for fallback/debugging.
  //
  // Step 2 — verifyAzureWifConnection():
  //   Customer has run the ARM template and clicks Verify in DCF.
  //   We exchange our GKE SA token for an ARM bearer via WIF (no client_secret).
  //   We call ARM to confirm the RG exists and read the dcfCorrelationId tag.
  //   We call Graph to get the SP object ID for audit storage.
  //   We update the DB row → status = connected.
  // ═══════════════════════════════════════════════════════════════════════════

  /// STEP 1 — Customer clicks "Connect Azure" in the DCF UI.
  ///
  /// Validates the 3 required fields, generates a dcfCorrelationId GUID, stores
  /// a pending_verification integration row, and returns the Azure Portal
  /// deep-link that opens DCF's public tokenized bootstrap template in the
  /// customer's tenant plus the underlying tokenized template URL.
  ///
  /// Body: { tenantId, clientId, subscriptionId, resourceGroupName, dcfCorrelationId? }
  Future<AzureWifRegisterResult> registerAzureWif(
    String projectId,
    Map<String, dynamic> body, {
    required String publicApiBaseUrl,
  }) async {
    IntegrationValidator.validateAzureWifRegisterInput(body);

    final tenantId = body['tenantId'].toString().trim();
    final clientId = _resolveAzureClientId(body);
    final subscriptionId = body['subscriptionId'].toString().trim();
    final resourceGroupName = body['resourceGroupName'].toString().trim();

    // Reuse caller-supplied ID (idempotent re-register) or generate a fresh one.
    final dcfCorrelationId =
        (body['dcfCorrelationId'] as String?) ?? generateSafeUniqueIdUUID();

    // GKE cluster OIDC issuer — DCF's identity.
    final gkeIssuer = _resolveGkeOidcIssuer();
    final now = DateTime.now().toUtc();
    final templateToken = generateSafeUniqueIdUUID();
    final templateExpiresAt = now.add(
      Duration(minutes: _azureTemplateTtlMinutes),
    );

    // ── Build the Azure Portal ARM template deployment deep-link ──────────
    //
    // CORRECT format per Microsoft docs:
    //   https://portal.azure.com/#@{tenantId}/create/Microsoft.Template/uri/{URL-encoded-template-url}
    //
    // The portal SPA handles OAuth login transparently — when an unauthenticated
    // user opens this URL, the portal stores the #fragment in the OAuth state
    // parameter, redirects to login.microsoftonline.com, and after auth restores
    // the fragment to land on the "Deploy a custom template" blade.
    //
    // ⚠️  DO NOT append /createUIDefinitionUri/ or /parameters/ — these are
    //     non-standard suffixes that break the portal's SPA router and cause
    //     the fragment to be lost after the OAuth redirect (the user sees only
    //     the login page and never reaches the deployment blade).
    //
    // Use DCF's tokenized template URL for Azure Portal so the portal receives
    // the per-register defaults rendered server-side. That route is public by
    // token and does not require Firebase auth.
    //
    // armParameters are returned so the frontend can show the exact values the
    // customer must confirm or paste into the Azure deployment form.
    // ──────────────────────────────────────────────────────────────────────────

    final armTemplateBaseUrl =
        (Platform.environment['DCF_ARM_TEMPLATE_URL'] ?? '').trim();
    if (armTemplateBaseUrl.isEmpty) {
      throw StateError(
        'DCF_ARM_TEMPLATE_URL env var is not set. '
        'Set it to the publicly accessible HTTPS URL of your '
        'bootstrap_arm.json template (e.g. a GitHub raw URL or '
        'Azure Blob Storage URL with CORS enabled for portal.azure.com).',
      );
    }

    final templateUrl = _buildAzureTemplateUrl(
      publicApiBaseUrl,
      projectId,
      templateScope: 'wif',
      token: templateToken,
    );
    final portalUrl = buildAzurePortalTemplateDeploymentUrl(
      tenantId: tenantId,
      templateUrl: templateUrl,
    );

    // ARM template defaults injected into the dynamic template URL.
    // Returned for UI visibility/debugging.
    final armParameters = <String, String>{
      'dcfClientId': clientId,
      'resourceGroupName': resourceGroupName,
      'gkeOidcIssuer': gkeIssuer,
      'gkeServiceAccountSubject': _resolveGkeServiceAccountSubject(),
      'dcfCorrelationId': dcfCorrelationId,
    };

    // Upsert: if a pending row already exists for this project + azure, update it.
    final existing = await findIntegration(projectId, 'azure');

    final Integration integration;
    if (existing != null && existing.isPendingVerification) {
      integration = await repository.updateIntegration(
        existing.copyWith(
          accountIdentifier: subscriptionId,
          config: {
            ...?existing.config,
            'tenant_id': tenantId,
            'client_id': clientId,
            'subscription_id': subscriptionId,
            'resource_group': resourceGroupName,
            'dcf_correlation_id': dcfCorrelationId,
            'auth_type': 'workload_identity_federation',
            'bootstrap_template_token': templateToken,
            'bootstrap_template_expires_at': templateExpiresAt
                .toIso8601String(),
          },
          status: 'pending_verification',
          updatedAt: now,
        ),
      );
    } else {
      integration = await repository.createIntegration(
        Integration(
          projectId: projectId,
          provider: 'azure',
          accountIdentifier: subscriptionId,
          config: {
            'tenant_id': tenantId,
            'client_id': clientId,
            'subscription_id': subscriptionId,
            'resource_group': resourceGroupName,
            'dcf_correlation_id': dcfCorrelationId,
            'auth_type': 'workload_identity_federation',
            'bootstrap_template_token': templateToken,
            'bootstrap_template_expires_at': templateExpiresAt
                .toIso8601String(),
          },
          status: 'pending_verification',
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    return AzureWifRegisterResult(
      integration: integration,
      dcfCorrelationId: dcfCorrelationId,
      portalUrl: portalUrl,
      templateUrl: templateUrl,
      armParameters: armParameters,
    );
  }

  /// Public template endpoint for Azure Portal custom deployment.
  ///
  /// Validates the per-register token/expiry and returns bootstrap_arm.json with
  /// injected parameter defaults so the portal blade auto-fills values.
  Future<Map<String, dynamic>> getAzureWifBootstrapTemplate(
    String projectId,
    String token,
  ) async {
    if (token.trim().isEmpty) {
      throw ArgumentError('Missing template token.');
    }

    final integration = await findIntegration(projectId, 'azure');
    if (integration == null) {
      throw ArgumentError(
        'No Azure integration found for project "$projectId". '
        'Call POST /integrations/azure/wif/register first.',
      );
    }

    final cfg = integration.config ?? const <String, dynamic>{};
    final savedToken = cfg['bootstrap_template_token']?.toString().trim() ?? '';
    if (savedToken.isEmpty || savedToken != token.trim()) {
      throw ArgumentError('Invalid Azure bootstrap template link.');
    }

    final expiresAtRaw =
        cfg['bootstrap_template_expires_at']?.toString().trim() ?? '';
    final expiresAt = DateTime.tryParse(expiresAtRaw)?.toUtc();
    if (expiresAt == null) {
      throw StateError(
        'Azure bootstrap template link is misconfigured. '
        'Call register again to generate a new link.',
      );
    }
    if (DateTime.now().toUtc().isAfter(expiresAt)) {
      throw StateError(
        'Azure bootstrap template link expired at ${expiresAt.toIso8601String()}. '
        'Call register again to generate a new link.',
      );
    }

    final resourceGroupName = cfg['resource_group']?.toString().trim() ?? '';
    final clientId = _resolveAzureClientId(cfg);
    final dcfCorrelationId = cfg['dcf_correlation_id']?.toString().trim() ?? '';
    if (resourceGroupName.isEmpty ||
        clientId.isEmpty ||
        dcfCorrelationId.isEmpty) {
      throw StateError(
        'Missing Azure bootstrap parameters. '
        'Call register again before opening the portal URL.',
      );
    }

    final baseTemplate = await _loadBaseArmTemplateJson();
    return _buildPrefilledArmTemplate(
      baseTemplate,
      defaults: {
        'dcfClientId': clientId,
        'resourceGroupName': resourceGroupName,
        'gkeOidcIssuer': _resolveGkeOidcIssuer(),
        'gkeServiceAccountSubject': _resolveGkeServiceAccountSubject(),
        'dcfCorrelationId': dcfCorrelationId,
      },
    );
  }

  /// Generates a tokenized public URL for the secondary Azure resources ARM
  /// template so Azure Portal can deploy App Service infrastructure in a
  /// customer-selected quota region.
  ///
  /// Body: { region | location }
  Future<AzureResourcesTemplateResult> createAzureResourcesTemplate(
    String projectId,
    Map<String, dynamic> body, {
    required String publicApiBaseUrl,
  }) async {
    IntegrationValidator.validateAzureResourcesTemplateInput(body);

    final integration = await _require(projectId, 'azure');
    if (!integration.isConnected) {
      throw StateError(
        'Azure WIF is not connected for this project. '
        'Complete Azure WIF verification before generating a resources template.',
      );
    }
    final cfg = integration.config ?? const <String, dynamic>{};
    final tenantId = cfg['tenant_id']?.toString().trim() ?? '';
    if (tenantId.isEmpty) {
      throw StateError(
        'Azure integration is missing tenant information. '
        'Complete Azure WIF setup before generating a resources template.',
      );
    }

    final requestedLocation =
        body['location']?.toString() ?? body['region']?.toString() ?? '';
    final location = IntegrationValidator.normalizeAzureLocation(
      requestedLocation,
    );

    final now = DateTime.now().toUtc();
    final templateToken = generateSafeUniqueIdUUID();
    final templateExpiresAt = now.add(
      Duration(minutes: _azureTemplateTtlMinutes),
    );

    final templateUrl = _buildAzureTemplateUrl(
      publicApiBaseUrl,
      projectId,
      templateScope: 'resources',
      token: templateToken,
    );
    final portalUrl = buildAzurePortalTemplateDeploymentUrl(
      tenantId: tenantId,
      templateUrl: templateUrl,
    );

    final updated = await repository.updateIntegration(
      integration.copyWith(
        config: {
          ...?integration.config,
          'resources_template_token': templateToken,
          'resources_template_expires_at': templateExpiresAt.toIso8601String(),
          'preferred_resource_location': location,
        },
        updatedAt: now,
      ),
    );

    return AzureResourcesTemplateResult(
      integration: updated,
      location: location,
      portalUrl: portalUrl,
      templateUrl: templateUrl,
    );
  }

  Future<Map<String, dynamic>> getAzureResourcesTemplate(
    String projectId,
    String token,
  ) async {
    if (token.trim().isEmpty) {
      throw ArgumentError('Missing template token.');
    }

    final integration = await findIntegration(projectId, 'azure');
    if (integration == null) {
      throw ArgumentError(
        'No Azure integration found for project \"$projectId\". '
        'Connect Azure before generating a resources template.',
      );
    }

    final cfg = integration.config ?? const <String, dynamic>{};
    final savedToken = cfg['resources_template_token']?.toString().trim() ?? '';
    if (savedToken.isEmpty || savedToken != token.trim()) {
      throw ArgumentError('Invalid Azure resources template link.');
    }

    final expiresAtRaw =
        cfg['resources_template_expires_at']?.toString().trim() ?? '';
    final expiresAt = DateTime.tryParse(expiresAtRaw)?.toUtc();
    if (expiresAt == null) {
      throw StateError(
        'Azure resources template link is misconfigured. '
        'Generate a new link from the Azure resources step.',
      );
    }
    if (DateTime.now().toUtc().isAfter(expiresAt)) {
      throw StateError(
        'Azure resources template link expired at ${expiresAt.toIso8601String()}. '
        'Generate a new link from the Azure resources step.',
      );
    }

    final location =
        cfg['preferred_resource_location']?.toString().trim() ?? '';
    if (location.isEmpty) {
      throw StateError(
        'Missing Azure resources template location. '
        'Generate a new link from the Azure resources step.',
      );
    }

    final baseTemplate = await _loadJsonTemplateFromEnv(
      envVarName: 'DCF_AZURE_RESOURCES_TEMPLATE_URL',
      templateLabel: 'resources_arm.json',
    );
    return _buildPrefilledArmTemplate(
      baseTemplate,
      defaults: {'location': location},
    );
  }

  /// STEP 2 — Customer has run the ARM template and clicks "Verify" in DCF UI.
  ///
  /// Body: { tenantId?, clientId?, subscriptionId?, resourceGroupName?, dcfCorrelationId? }
  ///
  /// What this does:
  ///   a. Reads the kubelet-mounted GKE SA token (refreshed automatically).
  ///   b. Exchanges it for an ARM bearer via WIF (no client_secret ever stored).
  ///   c. GET /resourcegroups/{rg}  → confirms RG exists + reads dcfCorrelationId tag.
  ///   d. GET /servicePrincipals?filter=appId eq ...  → gets SP object ID for audit.
  ///   e. Updates the DB row: status = connected, stores SP object ID.
  ///
  /// If any field is omitted, we fall back to the pending row created in Step 1.
  /// Callers can still pass all fields explicitly (backward compatible).
  Future<AzureWifVerifyResult> verifyAzureWifConnection(
    String projectId,
    Map<String, dynamic> body,
  ) async {
    // Read pending row first so verify can reuse values captured in Step 1.
    final existing = await findIntegration(projectId, 'azure');
    if (existing == null) {
      throw Exception(
        'No pending Azure integration for project "$projectId". '
        'Call POST /integrations/azure/wif/register first.',
      );
    }

    final cfg = existing.config ?? const <String, dynamic>{};

    String _pick(String bodyKey, String configKey) {
      final fromBody = body[bodyKey]?.toString().trim() ?? '';
      if (fromBody.isNotEmpty) return fromBody;
      return cfg[configKey]?.toString().trim() ?? '';
    }

    final resolvedInput = <String, dynamic>{
      'tenantId': _pick('tenantId', 'tenant_id'),
      'clientId': _pick('clientId', 'client_id'),
      'subscriptionId': _pick('subscriptionId', 'subscription_id'),
      'resourceGroupName': _pick('resourceGroupName', 'resource_group'),
      'dcfCorrelationId': _pick('dcfCorrelationId', 'dcf_correlation_id'),
    };

    IntegrationValidator.validateAzureWifOnboardInput(resolvedInput);

    final tenantId = resolvedInput['tenantId'] as String;
    final clientId = resolvedInput['clientId'] as String;
    final subscriptionId = resolvedInput['subscriptionId'] as String;
    final resourceGroupName = resolvedInput['resourceGroupName'] as String;
    final dcfCorrelationId = resolvedInput['dcfCorrelationId'] as String;

    // a. Read kubelet-mounted GKE SA token.
    final federatedToken = await _resolveFederatedToken({});

    // b. WIF token exchange → ARM bearer. No client_secret involved.
    final armToken = await _azureTokenWithFederated(
      tenantId,
      clientId,
      federatedToken,
    );

    // c. Verify the resource group exists and read its tags.
    await _verifyAzureResourceGroupWithTag(
      armToken,
      subscriptionId,
      resourceGroupName,
      dcfCorrelationId,
    );

    // d. Get SP object ID from Microsoft Graph for audit trail.
    final graphToken = await _azureTokenForGraph(
      tenantId,
      clientId,
      federatedToken,
    );
    final spObjectId = await _getServicePrincipalObjectId(graphToken, clientId);

    // e. Update DB row: pending_verification → connected.
    final now = DateTime.now().toUtc();
    final updated = await repository.updateIntegration(
      existing.copyWith(
        accountIdentifier: subscriptionId,
        config: {
          ...?existing.config,
          'tenant_id': tenantId,
          'subscription_id': subscriptionId,
          'resource_group': resourceGroupName,
          'dcf_correlation_id': dcfCorrelationId,
          'service_principal_object_id': spObjectId,
          'client_id': clientId,
          'auth_type': 'workload_identity_federation',
          'verified_at': now.toIso8601String(),
          'last_successful_arm_action': now.toIso8601String(),
        },
        status: 'connected',
        updatedAt: now,
      ),
    );

    return AzureWifVerifyResult(
      integration: updated,
      spObjectId: spObjectId,
      subscriptionId: subscriptionId,
      resourceGroup: resourceGroupName,
      lastSuccessfulAction: now.toIso8601String(),
    );
  }

  // ── Azure resource group verification WITH tag cross-check ─────────────────

  Future<AzureResourceVerificationResult> verifyAzureResources(
    String projectId,
  ) async {
    final integration = await _require(projectId, 'azure');
    final cfg = integration.config ?? const <String, dynamic>{};

    final tenantId = cfg['tenant_id']?.toString().trim() ?? '';
    final subscriptionId = cfg['subscription_id']?.toString().trim() ?? '';
    final resourceGroupName = cfg['resource_group']?.toString().trim() ?? '';
    final clientId = _resolveAzureClientId(cfg);

    if (tenantId.isEmpty ||
        clientId.isEmpty ||
        subscriptionId.isEmpty ||
        resourceGroupName.isEmpty) {
      throw Exception(
        'Azure integration is missing tenant, client, subscription, or resource group details.',
      );
    }

    final armToken = await azureTokenService.acquireArmToken(
      tenantId: tenantId,
      clientId: clientId,
    );
    final resources = await _listAzureResources(
      token: armToken,
      subscriptionId: subscriptionId,
      resourceGroupName: resourceGroupName,
    );

    final acrNames = <String>[];
    final appServicePlanNames = <String>[];
    final appServiceNames = <String>[];

    for (final resource in resources) {
      final type = resource['type']?.toString().toLowerCase() ?? '';
      final name = resource['name']?.toString().trim() ?? '';
      if (name.isEmpty) {
        continue;
      }

      switch (type) {
        case 'microsoft.containerregistry/registries':
          acrNames.add(name);
          break;
        case 'microsoft.web/serverfarms':
          appServicePlanNames.add(name);
          break;
        case 'microsoft.web/sites':
          appServiceNames.add(name);
          break;
      }
    }

    final resourceFlags = <String, bool>{
      'acr': acrNames.isNotEmpty,
      'appServicePlan': appServicePlanNames.isNotEmpty,
      'appService': appServiceNames.isNotEmpty,
    };
    final resourceNames = <String, List<String>>{
      'acr': acrNames,
      'appServicePlan': appServicePlanNames,
      'appService': appServiceNames,
    };
    final resourcesReady = resourceFlags.values.every((ready) => ready);
    final now = DateTime.now().toUtc();

    final updated = await repository.updateIntegration(
      integration.copyWith(
        config: {
          ...?integration.config,
          'last_resource_verification_at': now.toIso8601String(),
          'resources_ready': resourcesReady,
          'verified_resources': {
            'acr': {'exists': resourceFlags['acr'], 'names': acrNames},
            'appServicePlan': {
              'exists': resourceFlags['appServicePlan'],
              'names': appServicePlanNames,
            },
            'appService': {
              'exists': resourceFlags['appService'],
              'names': appServiceNames,
            },
          },
        },
        updatedAt: now,
      ),
    );

    return AzureResourceVerificationResult(
      integration: updated,
      resourcesReady: resourcesReady,
      resources: resourceFlags,
      resourceNames: resourceNames,
    );
  }

  Future<void> _verifyAzureResourceGroupWithTag(
    String token,
    String subscriptionId,
    String resourceGroup,
    String expectedCorrelationId,
  ) async {
    final res = await httpClient
        .get(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subscriptionId'
            '/resourcegroups/${Uri.encodeComponent(resourceGroup)}'
            '?api-version=2021-04-01',
          ),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode == 403) {
      throw Exception(
        'Contributor role assignment missing on "$resourceGroup" or not yet propagated. '
        'Wait up to 5 minutes and retry.',
      );
    }
    if (res.statusCode == 404) {
      throw Exception(
        'Resource group "$resourceGroup" not found in subscription "$subscriptionId". '
        'Make sure the ARM template completed successfully.',
      );
    }
    if (res.statusCode != 200) {
      throw Exception('Azure RG verification failed: ${res.statusCode}');
    }

    // Cross-verify the dcfCorrelationId tag set by the ARM template.
    // This proves the customer ran OUR template (not any random RG).
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final tags = (body['tags'] as Map<String, dynamic>?) ?? {};
    final taggedId = tags['dcfCorrelationId'] as String?;

    if (taggedId != null && taggedId != expectedCorrelationId) {
      throw Exception(
        'Correlation ID mismatch. '
        'Expected: $expectedCorrelationId, found: $taggedId. '
        'This resource group was not created by your DCF onboarding session.',
      );
    }
  }

  // ── Azure token for Microsoft Graph ────────────────────────────────────────

  Future<String> _azureTokenForGraph(
    String tenantId,
    String clientId,
    String federatedToken,
  ) async {
    return azureTokenService.acquireGraphToken(
      tenantId: tenantId,
      clientId: clientId,
      federatedToken: federatedToken,
    );
  }

  // ── Get SP object ID from Microsoft Graph ──────────────────────────────────

  Future<String?> _getServicePrincipalObjectId(
    String graphToken,
    String clientId,
  ) async {
    try {
      final res = await httpClient
          .get(
            Uri.parse(
              'https://graph.microsoft.com/v1.0/servicePrincipals'
              '?\$filter=appId eq \'$clientId\'&\$select=id,appId,displayName',
            ),
            headers: {
              'Authorization': 'Bearer $graphToken',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final value = (data['value'] as List?)?.cast<Map<String, dynamic>>();
        if (value != null && value.isNotEmpty) {
          return value.first['id'] as String?;
        }
      }
    } catch (_) {
      // Best-effort — SP object ID is for audit only, not required for WIF
    }
    return null;
  }

  // ── Azure client ID resolution ─────────────────────────────────────────────

  String _resolveAzureClientId(Map<String, dynamic> body) {
    final fromBody =
        body['clientId']?.toString().trim() ??
        body['client_id']?.toString().trim() ??
        '';
    return fromBody;
  }

  // ── Federated token resolution ─────────────────────────────────────────────

  Future<String> _resolveFederatedToken(Map<String, dynamic> body) async {
    final resolvedToken = await azureTokenService.resolveFederatedToken(
      overrideToken: body['federatedToken']?.toString(),
    );
    if (resolvedToken.isNotEmpty) return resolvedToken;

    // 2. From mounted file (production — kubelet refreshes automatically)
    final tokenFile =
        Platform.environment['AZURE_FEDERATED_TOKEN_FILE'] ??
        '/var/run/secrets/azure/tokens/azure-federated-token';
    final f = File(tokenFile);
    if (f.existsSync()) {
      return (await f.readAsString()).trim();
    }

    // 3. From env var (CI / staging)
    final env = Platform.environment['AZURE_FEDERATED_TOKEN'] ?? '';
    if (env.isNotEmpty) return env.trim();

    throw Exception(
      'Azure federated token not available. '
      'Ensure gke_pod_spec.yaml mounts a projected ServiceAccountToken '
      'with audience "api://AzureADTokenExchange".',
    );
  }

  // ── Azure token helpers ────────────────────────────────────────────────────

  Future<String> _azureTokenWithSecret(
    String tenantId,
    String clientId,
    String clientSecret, {
    List<String> scopes = const [AzureEntraTokenService.armScope],
  }) async {
    return azureTokenService.acquireTokenWithSecret(
      tenantId: tenantId,
      clientId: clientId,
      clientSecret: clientSecret,
      scopes: scopes,
    );
  }

  Future<String> _azureTokenWithFederated(
    String tenantId,
    String clientId,
    String federatedToken, {
    List<String> scopes = const [AzureEntraTokenService.armScope],
  }) async {
    return azureTokenService.acquireTokenWithAssertion(
      tenantId: tenantId,
      clientId: clientId,
      clientAssertion: federatedToken,
      scopes: scopes,
    );
  }

  Future<void> _verifyAzureResourceGroup(
    String token,
    String subscriptionId,
    String resourceGroup,
  ) async {
    final res = await httpClient
        .get(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subscriptionId'
            '/resourcegroups/${Uri.encodeComponent(resourceGroup)}'
            '?api-version=2021-04-01',
          ),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) return;
    if (res.statusCode == 403) {
      throw Exception(
        'Contributor role assignment missing on "$resourceGroup" or not yet propagated (wait up to 5 min).',
      );
    }
    if (res.statusCode == 404) {
      throw Exception(
        'Resource group "$resourceGroup" not found in subscription "$subscriptionId".',
      );
    }
    throw Exception('Azure RG verification failed: ${res.statusCode}');
  }

  Future<String> _getAzureSubscriptionId(String token) async {
    final res = await httpClient
        .get(
          Uri.parse(
            'https://management.azure.com/subscriptions?api-version=2020-01-01',
          ),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Failed to fetch Azure subscriptions: ${res.statusCode}');
    }
    final items =
        (jsonDecode(res.body) as Map<String, dynamic>)['value'] as List;
    if (items.isEmpty) throw Exception('No Azure subscriptions found');
    return (items.first as Map<String, dynamic>)['subscriptionId'] as String;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Bucket check + save
  // ═══════════════════════════════════════════════════════════════════════════

  Future<BucketCheckResult> checkBucket(
    String projectId,
    String provider,
    String bucketName,
  ) async {
    final integration = await _require(projectId, provider);
    switch (provider.toLowerCase()) {
      case 'aws':
        return _checkAwsBucket(integration, bucketName);
      case 'gcp':
        return _checkGcpBucket(integration, bucketName);
      case 'azure':
        return _checkAzureContainer(integration, bucketName);
      default:
        throw ArgumentError('Unsupported provider: $provider');
    }
  }

  Future<BucketConfigSummary> getBucketConfig(
    String projectId,
    String provider,
  ) async {
    final integration = await _require(projectId, provider);
    final config = integration.config ?? const <String, dynamic>{};
    final normalizedProvider = provider.toLowerCase();
    final bucketName = config['bucket_name']?.toString().trim() ?? '';
    final storageAccountName =
        config['storage_account_name']?.toString().trim() ?? '';
    final region = normalizedProvider == 'gcp' || normalizedProvider == 'aws'
        ? _firstNonEmptyConfigValue(config, [
            'region',
            normalizedProvider == 'gcp' ? 'gcp_region' : 'aws_region',
          ])
        : null;
    final artifactRepository = normalizedProvider == 'gcp'
        ? _firstNonEmptyConfigValue(config, [
            'artifactRepository',
            'artifact_repository',
          ])
        : null;
    final runtimeTarget = normalizedProvider == 'gcp'
        ? _normalizeOptionalGcpRuntimeTarget(
            _firstNonEmptyConfigValue(config, [
              'runtimeTarget',
              'runtime_target',
            ]),
          )
        : null;
    final serviceName = normalizedProvider == 'gcp'
        ? _firstNonEmptyConfigValue(config, ['serviceName', 'service_name'])
        : null;
    final namespace = normalizedProvider == 'gcp'
        ? _firstNonEmptyConfigValue(config, [
                'namespace',
                'k8sNamespace',
                'k8s_namespace',
              ]) ??
              'default'
        : null;
    final codebuildProject = normalizedProvider == 'aws'
        ? _firstNonEmptyConfigValue(config, [
            'codebuildProject',
            'codebuild_project',
          ])
        : null;
    final roleArn = normalizedProvider == 'aws'
        ? AwsOidcCredentialProvider.resolveRoleArn(config)
        : null;
    final ecrRepositoryUri = normalizedProvider == 'aws'
        ? _firstNonEmptyConfigValue(config, [
            'ecrRepositoryUri',
            'ecr_repository_uri',
          ])
        : null;
    final lambdaExecutionRoleArn = normalizedProvider == 'aws'
        ? _firstNonEmptyConfigValue(config, [
            'lambdaExecutionRoleArn',
            'lambda_execution_role_arn',
          ])
        : null;
    final awsConfigComplete =
        normalizedProvider != 'aws' ||
        (region != null &&
            roleArn != null &&
            codebuildProject != null &&
            ecrRepositoryUri != null &&
            lambdaExecutionRoleArn != null);

    if (bucketName.isEmpty || !awsConfigComplete) {
      return BucketConfigSummary(
        configured: false,
        bucketName: bucketName.isEmpty ? null : bucketName,
        region: region,
        artifactRepository: artifactRepository,
        runtimeTarget: runtimeTarget,
        serviceName: serviceName,
        namespace: namespace,
        codebuildProject: codebuildProject,
        roleArn: roleArn,
        ecrRepositoryUri: ecrRepositoryUri,
        lambdaExecutionRoleArn: lambdaExecutionRoleArn,
      );
    }

    return BucketConfigSummary(
      configured: true,
      bucketName: bucketName,
      storageAccountName: storageAccountName.isEmpty
          ? null
          : storageAccountName,
      region: region,
      artifactRepository: artifactRepository,
      runtimeTarget: runtimeTarget,
      serviceName: serviceName,
      namespace: namespace,
      codebuildProject: codebuildProject,
      roleArn: roleArn,
      ecrRepositoryUri: ecrRepositoryUri,
      lambdaExecutionRoleArn: lambdaExecutionRoleArn,
    );
  }

  Future<AwsIntegrationConfigSummary> getAwsIntegrationConfig(
    String projectId,
  ) async {
    final integration = await _require(projectId, 'aws');
    final config = integration.config ?? const <String, dynamic>{};
    final bucketName = _firstNonEmptyConfigValue(config, [
      'bucketName',
      'bucket_name',
    ]);
    final region = AwsOidcCredentialProvider.resolveRegion(config);
    final roleArn = AwsOidcCredentialProvider.resolveRoleArn(config);
    final codebuildProject = _firstNonEmptyConfigValue(config, [
      'codebuildProject',
      'codebuild_project',
    ]);
    final ecrRepositoryUri = _firstNonEmptyConfigValue(config, [
      'ecrRepositoryUri',
      'ecr_repository_uri',
    ]);
    final lambdaExecutionRoleArn = _firstNonEmptyConfigValue(config, [
      'lambdaExecutionRoleArn',
      'lambda_execution_role_arn',
    ]);

    return AwsIntegrationConfigSummary(
      configured:
          bucketName != null &&
          region != null &&
          roleArn != null &&
          codebuildProject != null &&
          ecrRepositoryUri != null &&
          lambdaExecutionRoleArn != null,
      bucketName: bucketName,
      region: region,
      roleArn: roleArn,
      codebuildProject: codebuildProject,
      ecrRepositoryUri: ecrRepositoryUri,
      lambdaExecutionRoleArn: lambdaExecutionRoleArn,
    );
  }

  Future<Integration> saveBucketConfig(
    String projectId,
    String provider,
    String bucketName, {
    String? region,
    String? artifactRepository,
    String? runtimeTarget,
    String? serviceName,
    String? namespace,
    String? codebuildProject,
    String? ecrRepositoryUri,
    String? lambdaExecutionRoleArn,
  }) async {
    final integration = await _require(projectId, provider);
    final normalizedProvider = provider.toLowerCase();
    if (normalizedProvider == 'azure') {
      final check = await _checkAzureContainerDetailed(integration, bucketName);
      if (!check.result.exists || !check.result.accessible) {
        throw Exception(
          check.result.message ??
              'Azure container validation failed. Configuration was not saved.',
        );
      }
      return repository.updateIntegration(
        integration.copyWith(
          config: {
            ...?integration.config,
            'bucket_name': bucketName,
            if (check.storageAccountName != null)
              'storage_account_name': check.storageAccountName,
          },
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    }
    if (normalizedProvider == 'gcp') {
      final nextConfig = <String, dynamic>{
        ...?integration.config,
        'bucket_name': bucketName,
      };
      final trimmedRegion = region?.trim() ?? '';
      final trimmedArtifactRepository = artifactRepository?.trim() ?? '';
      final normalizedRuntimeTarget = _normalizeGcpRuntimeTarget(runtimeTarget);
      final trimmedServiceName = serviceName?.trim() ?? '';
      final trimmedNamespace = namespace?.trim() ?? '';
      if (trimmedRegion.isNotEmpty) {
        nextConfig['region'] = trimmedRegion;
      }
      if (trimmedArtifactRepository.isNotEmpty) {
        nextConfig['artifact_repository'] = trimmedArtifactRepository;
      }
      nextConfig['runtime_target'] = normalizedRuntimeTarget;
      if (trimmedServiceName.isNotEmpty) {
        nextConfig['service_name'] = trimmedServiceName;
      }
      if (trimmedNamespace.isNotEmpty) {
        nextConfig['namespace'] = trimmedNamespace;
      }
      return repository.updateIntegration(
        integration.copyWith(
          config: nextConfig,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    }
    if (normalizedProvider == 'aws') {
      final check = await _checkAwsBucket(integration, bucketName);
      if (!check.exists || !check.accessible) {
        throw Exception(
          check.message ??
              'AWS S3 bucket validation failed. Configuration was not saved.',
        );
      }
      final nextConfig = <String, dynamic>{
        ...?integration.config,
        'bucket_name': bucketName,
      };
      final trimmedCodebuildProject = codebuildProject?.trim() ?? '';
      if (trimmedCodebuildProject.isNotEmpty) {
        nextConfig['codebuild_project'] = trimmedCodebuildProject;
      }
      final trimmedEcrRepositoryUri = ecrRepositoryUri?.trim() ?? '';
      if (trimmedEcrRepositoryUri.isNotEmpty) {
        nextConfig['ecr_repository_uri'] = trimmedEcrRepositoryUri;
      }
      final trimmedLambdaExecutionRoleArn =
          lambdaExecutionRoleArn?.trim() ?? '';
      if (trimmedLambdaExecutionRoleArn.isNotEmpty) {
        nextConfig['lambda_execution_role_arn'] = trimmedLambdaExecutionRoleArn;
      }
      return repository.updateIntegration(
        integration.copyWith(
          config: nextConfig,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
    }
    return repository.updateIntegration(
      integration.copyWith(
        config: {...?integration.config, 'bucket_name': bucketName},
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  String? _firstNonEmptyConfigValue(
    Map<String, dynamic> config,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = config[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  String? _normalizeOptionalGcpRuntimeTarget(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) return null;
    return _normalizeGcpRuntimeTarget(normalized);
  }

  String _normalizeGcpRuntimeTarget(String? value) {
    final normalized = (value ?? '').trim().toLowerCase().replaceAll('-', '_');
    if (normalized.isEmpty) {
      throw ArgumentError('Missing required field: runtimeTarget');
    }
    if (normalized == 'cloudrun') return 'cloud_run';
    if (normalized == 'cloud_run' || normalized == 'gke') return normalized;
    throw ArgumentError('Unsupported GCP runtimeTarget: $value');
  }

  Future<BucketCheckResult> _checkAwsBucket(
    Integration i,
    String bucketName,
  ) async {
    final cfg = i.config ?? const <String, dynamic>{};
    final authType = cfg['auth_type']?.toString().trim() ?? '';
    final region = AwsOidcCredentialProvider.resolveRegion(cfg);

    if (authType != 'oidc_web_identity' ||
        AwsOidcCredentialProvider.resolveRoleArn(cfg) == null ||
        region == null) {
      return const BucketCheckResult(
        exists: false,
        accessible: false,
        message:
            'Connected AWS integration must use OIDC (role_arn, region, oidc_token_path). '
            'Reconnect this project through /integrations/aws/oidc/verify.',
      );
    }

    try {
      final credentials = await _awsOidcCredentialProvider
          .assumeRoleWithWebIdentity(
            config: cfg,
            roleSessionName: 'dcf-bucket-check',
          );
      final host = '$bucketName.s3.$region.amazonaws.com';
      const payloadHash = 'UNSIGNED-PAYLOAD';
      final headers = AwsOidcCredentialProvider.buildAwsSigV4Headers(
        method: 'HEAD',
        host: host,
        canonicalUri: '/',
        region: region,
        service: 's3',
        payloadHash: payloadHash,
        credentials: credentials,
      );
      final res = await httpClient
          .head(Uri.parse('https://$host/'), headers: headers)
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        return BucketCheckResult(
          exists: true,
          accessible: true,
          region: region,
          message: 'Bucket is accessible',
        );
      }
      if (res.statusCode == 403) {
        return BucketCheckResult(
          exists: true,
          accessible: false,
          region: region,
          message: 'Bucket exists but access is denied',
        );
      }
      if (res.statusCode == 404) {
        return BucketCheckResult(
          exists: false,
          accessible: false,
          region: region,
          message: 'Bucket does not exist',
        );
      }
      return BucketCheckResult(
        exists: false,
        accessible: false,
        region: region,
        message: 'Unexpected status: ${res.statusCode}',
      );
    } catch (e) {
      return BucketCheckResult(
        exists: false,
        accessible: false,
        message: 'Connection failed: $e',
      );
    }
  }

  Future<BucketCheckResult> _checkGcpBucket(
    Integration i,
    String bucketName,
  ) async {
    final cfg = i.config!;
    final authType =
        cfg['auth_type']?.toString().trim() ?? 'workload_identity_federation';
    final serviceAccountEmail =
        cfg['service_account_email']?.toString().trim() ?? '';

    if (authType != 'workload_identity_federation' ||
        serviceAccountEmail.isEmpty) {
      return const BucketCheckResult(
        exists: false,
        accessible: false,
        message:
            'Connected GCP integration must use Workload Identity Federation. '
            'Reconnect this project through /integrations/gcp/wif/connect.',
      );
    }

    try {
      final accessToken = await _gcpImpersonationService
          .exchangeProjectedKubernetesTokenForAccessToken(
            serviceAccountEmail: serviceAccountEmail,
            workloadIdentitySource: cfg,
          );
      final res = await httpClient.get(
        Uri.parse(
          'https://storage.googleapis.com/storage/v1/b/'
          '${Uri.encodeComponent(bucketName)}',
        ),
        headers: {'Authorization': 'Bearer ${accessToken.accessToken}'},
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final region = data['location'] as String?;
        return BucketCheckResult(
          exists: true,
          accessible: true,
          region: region,
          message: 'Bucket is accessible',
        );
      }
      if (res.statusCode == 403) {
        return BucketCheckResult(
          exists: true,
          accessible: false,
          message: 'Bucket exists but access is denied',
        );
      }
      if (res.statusCode == 404) {
        return BucketCheckResult(
          exists: false,
          accessible: false,
          message: 'Bucket does not exist',
        );
      }
      return BucketCheckResult(
        exists: false,
        accessible: false,
        message: 'Unexpected response: ${res.statusCode}',
      );
    } catch (e) {
      return BucketCheckResult(
        exists: false,
        accessible: false,
        message: 'GCS check failed: $e',
      );
    }
  }

  Future<BucketCheckResult> _checkAzureContainer(
    Integration i,
    String containerName,
  ) async {
    final details = await _checkAzureContainerDetailed(i, containerName);
    return details.result;
  }

  Future<_AzureContainerCheckDetails> _checkAzureContainerDetailed(
    Integration i,
    String containerName,
  ) async {
    final cfg = i.config!;
    final tenant = cfg['tenant_id']?.toString().trim() ?? '';
    final sub = cfg['subscription_id']?.toString().trim() ?? '';
    final rg = cfg['resource_group']?.toString().trim() ?? '';
    final clientId = _resolveAzureClientId(cfg);
    final configuredStorageAccount =
        cfg['storage_account_name']?.toString().trim() ?? '';

    if (tenant.isEmpty || sub.isEmpty || rg.isEmpty || clientId.isEmpty) {
      return const _AzureContainerCheckDetails(
        result: BucketCheckResult(
          exists: false,
          accessible: false,
          message:
              'Azure integration is missing tenant, subscription, resource group, or client configuration.',
        ),
      );
    }

    try {
      final armToken = await _azureTokenForScope(cfg, const [
        AzureEntraTokenService.armScope,
      ]);
      final storageToken = await _azureTokenForScope(cfg, const [
        AzureEntraTokenService.storageScope,
      ]);
      final candidates = await _resolveAzureStorageAccounts(
        subscriptionId: sub,
        resourceGroupName: rg,
        armToken: armToken,
        configuredStorageAccount: configuredStorageAccount,
      );

      if (candidates.isEmpty) {
        return const _AzureContainerCheckDetails(
          result: BucketCheckResult(
            exists: false,
            accessible: false,
            message:
                'No Azure storage accounts found in the configured resource group.',
          ),
        );
      }

      for (final candidate in candidates) {
        final existenceResponse = await httpClient
            .get(
              Uri.parse(
                'https://management.azure.com/subscriptions/$sub'
                '/resourceGroups/${Uri.encodeComponent(rg)}'
                '/providers/Microsoft.Storage/storageAccounts/${Uri.encodeComponent(candidate.name)}'
                '/blobServices/default/containers/${Uri.encodeComponent(containerName)}'
                '?api-version=2023-01-01',
              ),
              headers: {'Authorization': 'Bearer $armToken'},
            )
            .timeout(const Duration(seconds: 10));

        if (existenceResponse.statusCode == 404) {
          continue;
        }

        if (existenceResponse.statusCode == 200) {
          final accessResponse = await httpClient
              .head(
                Uri.https(
                  '${candidate.name}.blob.core.windows.net',
                  '/$containerName',
                  {'restype': 'container'},
                ),
                headers: {
                  'Authorization': 'Bearer $storageToken',
                  'x-ms-date': HttpDate.format(DateTime.now().toUtc()),
                  'x-ms-version': '2023-11-03',
                },
              )
              .timeout(const Duration(seconds: 10));

          if (accessResponse.statusCode == 200) {
            return _AzureContainerCheckDetails(
              result: BucketCheckResult(
                exists: true,
                accessible: true,
                region: candidate.location,
                message: 'Azure container is accessible',
              ),
              storageAccountName: candidate.name,
            );
          }

          if (accessResponse.statusCode == 403) {
            return _AzureContainerCheckDetails(
              result: BucketCheckResult(
                exists: true,
                accessible: false,
                region: candidate.location,
                message:
                    'Azure container exists but blob access is denied. Grant Storage Blob Data Reader or Contributor.',
              ),
              storageAccountName: candidate.name,
            );
          }

          return _AzureContainerCheckDetails(
            result: BucketCheckResult(
              exists: true,
              accessible: false,
              region: candidate.location,
              message:
                  'Azure container exists but the blob access check failed with status ${accessResponse.statusCode}.',
            ),
            storageAccountName: candidate.name,
          );
        }

        if (existenceResponse.statusCode == 403) {
          return _AzureContainerCheckDetails(
            result: BucketCheckResult(
              exists: false,
              accessible: false,
              region: candidate.location,
              message:
                  'Azure management access is denied for storage account "${candidate.name}". Verify Contributor access on the resource group.',
            ),
            storageAccountName: candidate.name,
          );
        }

        return _AzureContainerCheckDetails(
          result: BucketCheckResult(
            exists: false,
            accessible: false,
            region: candidate.location,
            message:
                'Azure container check failed for storage account "${candidate.name}" with status ${existenceResponse.statusCode}.',
          ),
          storageAccountName: candidate.name,
        );
      }

      return const _AzureContainerCheckDetails(
        result: BucketCheckResult(
          exists: false,
          accessible: false,
          message:
              'Azure container does not exist in any storage account in the configured resource group.',
        ),
      );
    } catch (e) {
      return _AzureContainerCheckDetails(
        result: BucketCheckResult(
          exists: false,
          accessible: false,
          message: 'Azure check failed: $e',
        ),
      );
    }
  }

  Future<List<_AzureStorageAccountCandidate>> _resolveAzureStorageAccounts({
    required String subscriptionId,
    required String resourceGroupName,
    required String armToken,
    required String configuredStorageAccount,
  }) async {
    final candidates = <_AzureStorageAccountCandidate>[];
    final seen = <String>{};

    void addCandidate(String name, {String? location}) {
      final normalized = name.trim();
      if (normalized.isEmpty || !seen.add(normalized)) {
        return;
      }
      candidates.add(
        _AzureStorageAccountCandidate(name: normalized, location: location),
      );
    }

    addCandidate(configuredStorageAccount);

    final res = await httpClient
        .get(
          Uri.parse(
            'https://management.azure.com/subscriptions/$subscriptionId'
            '/resourceGroups/${Uri.encodeComponent(resourceGroupName)}'
            '/providers/Microsoft.Storage/storageAccounts'
            '?api-version=2023-01-01',
          ),
          headers: {'Authorization': 'Bearer $armToken'},
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode == 200) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final values = (body['value'] as List? ?? const <dynamic>[])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item));
      for (final item in values) {
        addCandidate(
          item['name']?.toString() ?? '',
          location: item['location']?.toString(),
        );
      }
      return candidates;
    }

    if (res.statusCode == 403) {
      throw Exception(
        'Contributor role assignment missing on "$resourceGroupName" or not yet propagated.',
      );
    }

    if (res.statusCode == 404) {
      throw Exception(
        'Azure resource group "$resourceGroupName" not found in subscription "$subscriptionId".',
      );
    }

    throw Exception(
      'Azure storage account listing failed: ${res.statusCode} ${res.body}',
    );
  }

  Future<String> _azureTokenForScope(
    Map<String, dynamic> cfg,
    List<String> scopes,
  ) async {
    final tenantId = cfg['tenant_id']?.toString().trim() ?? '';
    final clientId = _resolveAzureClientId(cfg);
    final authType =
        cfg['auth_type']?.toString().trim() ?? 'workload_identity_federation';

    if (authType == 'client_secret') {
      final encryptedSecret = cfg['encrypted_secret']?.toString().trim() ?? '';
      if (encryptedSecret.isEmpty) {
        throw Exception(
          'Azure client secret is missing from the integration configuration.',
        );
      }
      final clientSecret = encryption.decrypt(encryptedSecret);
      return _azureTokenWithSecret(
        tenantId,
        clientId,
        clientSecret,
        scopes: scopes,
      );
    }

    final fedToken = await _resolveFederatedToken({});
    return _azureTokenWithFederated(
      tenantId,
      clientId,
      fedToken,
      scopes: scopes,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Disconnect — marks disconnected, deprovisions Azure resources, returns
  // portal links for the 2 manual cleanup steps the customer must do.
  // ═══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> _listAzureResources({
    required String token,
    required String subscriptionId,
    required String resourceGroupName,
  }) async {
    final resources = <Map<String, dynamic>>[];
    Uri? nextUri = Uri.parse(
      'https://management.azure.com/subscriptions/$subscriptionId'
      '/resourceGroups/${Uri.encodeComponent(resourceGroupName)}'
      '/resources?api-version=2021-04-01',
    );

    while (nextUri != null) {
      final res = await httpClient
          .get(nextUri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final pageItems = (data['value'] as List? ?? const <dynamic>[])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        resources.addAll(pageItems);

        final nextLink = data['nextLink']?.toString().trim() ?? '';
        nextUri = nextLink.isEmpty ? null : Uri.parse(nextLink);
        continue;
      }

      if (res.statusCode == 403) {
        throw Exception(
          'Azure ARM resource listing failed with 403. Contributor role assignment may be missing or not yet propagated for "$resourceGroupName".',
        );
      }
      if (res.statusCode == 404) {
        throw Exception(
          'Azure resource group "$resourceGroupName" not found in subscription "$subscriptionId".',
        );
      }

      throw Exception(
        'Azure ARM resource listing failed: ${res.statusCode} ${res.body}',
      );
    }

    return resources;
  }

  Future<Map<String, dynamic>> disconnectIntegration(
    String projectId,
    String provider,
  ) async {
    final i = await _require(projectId, provider);

    List<String> deleted = [];
    String? deprovisionWarning;

    // Azure WIF: deprovision the 4 ARM resources before marking disconnected.
    // Best-effort: if deprovisioning fails we still mark disconnected.
    if (provider.toLowerCase() == 'azure' && i.isConnected) {
      try {
        final r = await azureProvisioning.deprovisionFunctionApp(projectId);
        deleted = r.deletedResources;
      } on Exception catch (e) {
        deprovisionWarning = e.toString().replaceFirst('Exception: ', '');
      }
    }

    final updated = await repository.updateIntegration(
      i.copyWith(
        status: 'disconnected',
        updatedAt: DateTime.now().toUtc(),
        config: {
          ...?i.config,
          'disconnected_at': DateTime.now().toUtc().toIso8601String(),
        },
      ),
    );

    // Build Azure Portal links for the 2 manual steps the customer must do.
    List<Map<String, dynamic>>? manualSteps;
    if (provider.toLowerCase() == 'azure') {
      final cfg = i.config ?? {};
      final tenant = cfg['tenant_id'] as String? ?? '';
      final sub = cfg['subscription_id'] as String? ?? '';
      final rg = cfg['resource_group'] as String? ?? '';
      final spId = cfg['service_principal_object_id'] as String?;

      manualSteps = [
        {
          'step': 1,
          'description':
              'Remove the DCF Contributor role assignment from the resource group',
          'portalLink':
              'https://portal.azure.com/#@$tenant/resource/subscriptions/$sub'
              '/resourceGroups/$rg/users',
        },
        if (spId != null)
          {
            'step': 2,
            'description': 'Delete the DCF enterprise application from Entra',
            'portalLink':
                'https://portal.azure.com/#view/Microsoft_AAD_IAM/ManagedAppMenuBlade'
                '/~/Overview/objectId/$spId',
          },
      ];
    }

    return {
      'integration': updated.toJson(),
      if (deleted.isNotEmpty) 'deletedResources': deleted,
      if (deprovisionWarning != null) 'deprovisionWarning': deprovisionWarning,
      if (manualSteps != null) 'manualSteps': manualSteps,
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Helpers
  // ═══════════════════════════════════════════════════════════════════════════

  int get _azureTemplateTtlMinutes {
    final raw =
        (Platform.environment['AZURE_TEMPLATE_TTL_MINUTES'] ??
                Platform.environment['AZURE_WIF_TEMPLATE_TTL_MINUTES'] ??
                '30')
            .trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 1440) {
      return 30;
    }
    return parsed;
  }

  String _resolveGkeOidcIssuer() =>
      (Platform.environment['GKE_OIDC_ISSUER'] ?? '').trim().isEmpty
      ? _defaultGkeOidcIssuer
      : (Platform.environment['GKE_OIDC_ISSUER'] ?? '').trim();

  String _resolveGkeServiceAccountSubject() {
    final subject = (Platform.environment['GKE_SERVICE_ACCOUNT_SUBJECT'] ?? '')
        .trim();
    return subject.isEmpty ? _defaultGkeServiceAccountSubject : subject;
  }

  String _buildAzureTemplateUrl(
    String publicApiBaseUrl,
    String projectId, {
    required String templateScope,
    required String token,
  }) {
    final base = publicApiBaseUrl.trim();
    final baseUri = Uri.tryParse(base);
    if (baseUri == null || !baseUri.hasScheme || baseUri.host.isEmpty) {
      throw ArgumentError(
        'publicApiBaseUrl must be an absolute URL '
        '(example: https://api.dartcloudfunctions.com).',
      );
    }

    final baseSegments = baseUri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final templateUri = Uri(
      scheme: baseUri.scheme,
      userInfo: baseUri.userInfo,
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      pathSegments: [
        ...baseSegments,
        'api',
        'v1',
        'projects',
        projectId,
        'integrations',
        'azure',
        templateScope,
        'template',
        token,
      ],
    );
    return templateUri.toString();
  }

  Future<Map<String, dynamic>> _loadBaseArmTemplateJson() async {
    return _loadJsonTemplateFromEnv(
      envVarName: 'DCF_ARM_TEMPLATE_URL',
      templateLabel: 'bootstrap_arm.json',
    );
  }

  Future<Map<String, dynamic>> _loadJsonTemplateFromEnv({
    required String envVarName,
    required String templateLabel,
  }) async {
    final templateUrl = (Platform.environment[envVarName] ?? '').trim();
    if (templateUrl.isEmpty) {
      throw StateError(
        '$envVarName env var is not set. '
        'Set it to the publicly accessible HTTPS URL of your '
        '$templateLabel template (e.g. a GitHub raw URL or '
        'Azure Blob Storage URL with CORS enabled for portal.azure.com).',
      );
    }

    final uri = Uri.tryParse(templateUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw StateError('$envVarName is not a valid absolute URL.');
    }

    final res = await httpClient.get(uri).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw StateError(
        'Failed to download $templateLabel from $envVarName '
        '(HTTP ${res.statusCode}).',
      );
    }

    final decoded = jsonDecode(res.body);
    if (decoded is! Map) {
      throw StateError('$templateLabel must be a JSON object.');
    }

    return Map<String, dynamic>.from(decoded);
  }

  Map<String, dynamic> _buildPrefilledArmTemplate(
    Map<String, dynamic> baseTemplate, {
    required Map<String, String> defaults,
  }) {
    final rendered = Map<String, dynamic>.from(baseTemplate);
    final rawParameters = rendered['parameters'];
    if (rawParameters is! Map) {
      throw StateError(
        'ARM template must contain a top-level "parameters" object.',
      );
    }

    final parameters = Map<String, dynamic>.from(rawParameters);
    for (final entry in defaults.entries) {
      final rawParam = parameters[entry.key];
      if (rawParam is Map) {
        final param = Map<String, dynamic>.from(rawParam);
        param['defaultValue'] = entry.value;
        parameters[entry.key] = param;
      } else {
        parameters[entry.key] = {'type': 'string', 'defaultValue': entry.value};
      }
    }
    rendered['parameters'] = parameters;
    return rendered;
  }

  Future<Integration> _require(String projectId, String provider) async {
    final match = (await repository.getIntegrationsByProject(projectId))
        .where((i) => i.provider.toLowerCase() == provider.toLowerCase())
        .firstOrNull;
    if (match == null) {
      throw Exception(
        'No $provider integration found for project "$projectId"',
      );
    }
    return match;
  }

  Future<Integration?> findIntegration(
    String projectId,
    String provider,
  ) async {
    return (await repository.getIntegrationsByProject(projectId))
        .where((i) => i.provider.toLowerCase() == provider.toLowerCase())
        .firstOrNull;
  }

  // ── AWS SigV4 ──────────────────────────────────────────────────────────────
  void dispose() => httpClient.close();
}
