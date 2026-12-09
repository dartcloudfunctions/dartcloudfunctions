/// All input validation for the integration module.
/// Throws [ArgumentError] on invalid input — callers convert to HTTP 400.
class IntegrationValidator {
  IntegrationValidator._();

  // ═══════════════════════════════════════════════════════════════════════════
  // Provider-specific connect validators
  // ═══════════════════════════════════════════════════════════════════════════

  static void validateAzureInput(Map<String, dynamic> body) {
    final guidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    // tenantId is always required
    final tenantId = body['tenantId']?.toString() ?? '';
    if (tenantId.isEmpty)
      throw ArgumentError('Missing required field: tenantId');
    if (!guidPattern.hasMatch(tenantId)) {
      throw ArgumentError('Invalid Azure tenantId format (must be a GUID)');
    }

    // Legacy path: clientId + clientSecret
    final hasSecret =
        body['clientId'] != null &&
        body['clientId'].toString().isNotEmpty &&
        body['clientSecret'] != null &&
        body['clientSecret'].toString().isNotEmpty;
    if (hasSecret) {
      if (!guidPattern.hasMatch(body['clientId'] as String)) {
        throw ArgumentError('Invalid Azure clientId format (must be a GUID)');
      }
      return; // secret path — subscriptionId not required at this stage
    }

    // WIF path: subscriptionId + resourceGroup + servicePrincipalObjectId
    for (final field in [
      'clientId',
      'subscriptionId',
      'resourceGroup',
      'servicePrincipalObjectId',
    ]) {
      if (!body.containsKey(field) ||
          body[field] == null ||
          body[field].toString().isEmpty) {
        throw ArgumentError('Missing required field: $field');
      }
    }
    if (!guidPattern.hasMatch(body['clientId'] as String)) {
      throw ArgumentError('Invalid Azure clientId format (must be a GUID)');
    }
    if (!guidPattern.hasMatch(body['subscriptionId'] as String)) {
      throw ArgumentError(
        'Invalid Azure subscriptionId format (must be a GUID)',
      );
    }
    if (!guidPattern.hasMatch(body['servicePrincipalObjectId'] as String)) {
      throw ArgumentError(
        'Invalid servicePrincipalObjectId format (must be a GUID)',
      );
    }
    _validateResourceGroupName(body['resourceGroup'] as String);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Azure WIF two-step onboarding validators
  // ═══════════════════════════════════════════════════════════════════════════

  /// Validates the body for both Step 1 (register) and Step 2 (verify).
  static void validateAzureWifOnboardInput(Map<String, dynamic> body) {
    final guidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    for (final field in [
      'tenantId',
      'clientId',
      'subscriptionId',
      'dcfCorrelationId',
    ]) {
      final v = body[field]?.toString() ?? '';
      if (v.isEmpty) throw ArgumentError('Missing required field: $field');
      if (!guidPattern.hasMatch(v)) {
        throw ArgumentError(
          '$field must be a valid GUID (format: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx)',
        );
      }
    }

    _requireNonEmpty(body, 'resourceGroupName');
    _validateResourceGroupName(body['resourceGroupName'] as String);
  }

  /// Validates Step 1 register body (dcfCorrelationId is optional — we generate it).
  static void validateAzureWifRegisterInput(Map<String, dynamic> body) {
    final guidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );

    for (final field in ['tenantId', 'clientId', 'subscriptionId']) {
      final v = body[field]?.toString() ?? '';
      if (v.isEmpty) throw ArgumentError('Missing required field: $field');
      if (!guidPattern.hasMatch(v)) {
        throw ArgumentError('$field must be a valid GUID');
      }
    }

    _requireNonEmpty(body, 'resourceGroupName');
    _validateResourceGroupName(body['resourceGroupName'] as String);

    // dcfCorrelationId is optional at register time — we generate it if absent
    final corrId = body['dcfCorrelationId']?.toString() ?? '';
    if (corrId.isNotEmpty && !guidPattern.hasMatch(corrId)) {
      throw ArgumentError('dcfCorrelationId must be a valid GUID if provided');
    }
  }

  static void validateAzureResourcesTemplateInput(Map<String, dynamic> body) {
    final rawLocation =
        body['location']?.toString() ?? body['region']?.toString() ?? '';
    if (rawLocation.trim().isEmpty) {
      throw ArgumentError('Missing required field: region');
    }

    normalizeAzureLocation(rawLocation);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // AWS OIDC (WIF) validators
  // ═══════════════════════════════════════════════════════════════════════════

  /// Validates the body for AWS OIDC verify:
  ///   roleArn — arn:aws:iam::<ACCOUNT_ID>:role/<RoleName>
  ///   region  — us-east-1, eu-west-2, etc.
  static void validateAwsOidcVerifyInput(Map<String, dynamic> body) {
    _requireNonEmpty(body, 'roleArn');
    _requireNonEmpty(body, 'region');

    final roleArn = body['roleArn'].toString().trim();
    if (!RegExp(r'^arn:aws:iam::\d{12}:role/.+$').hasMatch(roleArn)) {
      throw ArgumentError(
        'Invalid IAM Role ARN format. '
        'Expected: arn:aws:iam::<12-digit-account-id>:role/<RoleName>',
      );
    }

    _validateAwsRegion(body['region'].toString().trim());
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // GCP WIF (Workload Identity) validators
  // ═══════════════════════════════════════════════════════════════════════════

  /// Validates the canonical body for GCP WIF connect/verify:
  ///   gcpProjectId
  ///   serviceAccountEmail
  ///   workloadIdentityProjectNumber
  ///   workloadIdentityPool
  ///   workloadIdentityProvider
  static void validateGcpWifInput(Map<String, dynamic> body) {
    _requireNonEmpty(body, 'gcpProjectId');
    _requireNonEmpty(body, 'serviceAccountEmail');
    _requireNonEmpty(body, 'workloadIdentityProjectNumber');
    _requireNonEmpty(body, 'workloadIdentityPool');
    _requireNonEmpty(body, 'workloadIdentityProvider');

    final projectId = body['gcpProjectId'].toString().trim();
    // GCP project IDs: 6-30 chars, lowercase letters, digits, hyphens.
    // Must start with a letter and not end with a hyphen.
    if (!RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').hasMatch(projectId)) {
      throw ArgumentError(
        'Invalid GCP Project ID format. '
        'Must be 6–30 lowercase letters, digits, or hyphens. '
        'Must start with a letter and not end with a hyphen.',
      );
    }

    final email = body['serviceAccountEmail'].toString().trim();
    // GCP SA emails: <name>@<project>.iam.gserviceaccount.com
    if (!RegExp(
      r'^[a-z][a-z0-9-]*@[a-z][a-z0-9-]*\.iam\.gserviceaccount\.com$',
    ).hasMatch(email)) {
      throw ArgumentError(
        'Invalid GCP Service Account Email format. '
        'Expected: <name>@<project>.iam.gserviceaccount.com',
      );
    }

    final workloadIdentityAudience =
        body['workloadIdentityAudience']?.toString().trim() ?? '';
    if (workloadIdentityAudience.isNotEmpty) {
      throw ArgumentError(
        'workloadIdentityAudience is not supported on the public GCP WIF API. '
        'Send workloadIdentityProjectNumber, workloadIdentityPool, and '
        'workloadIdentityProvider instead.',
      );
    }

    final workloadIdentityProviderResource =
        body['workloadIdentityProviderResource']?.toString().trim() ?? '';
    if (workloadIdentityProviderResource.isNotEmpty) {
      throw ArgumentError(
        'workloadIdentityProviderResource is not supported on the public GCP WIF API. '
        'Send workloadIdentityProjectNumber, workloadIdentityPool, and '
        'workloadIdentityProvider instead.',
      );
    }

    final projectNumber = body['workloadIdentityProjectNumber']
        .toString()
        .trim();
    if (!RegExp(r'^\d+$').hasMatch(projectNumber)) {
      throw ArgumentError(
        'workloadIdentityProjectNumber must be the numeric project number of the identity-host project.',
      );
    }

    final pool = body['workloadIdentityPool'].toString().trim();
    if (!_looksLikeWorkloadIdentityId(pool)) {
      throw ArgumentError(
        'workloadIdentityPool must be a workload identity pool ID, not "$pool".',
      );
    }

    final provider = body['workloadIdentityProvider'].toString().trim();
    if (!_looksLikeWorkloadIdentityId(provider)) {
      throw ArgumentError(
        'workloadIdentityProvider must be a workload identity provider ID, not "$provider".',
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Bucket / container name validators — all providers
  // ═══════════════════════════════════════════════════════════════════════════

  static void validateBucketName(String provider, String name) {
    if (name.trim().isEmpty) throw ArgumentError('Bucket name cannot be empty');
    switch (provider.toLowerCase()) {
      case 'aws':
        _validateAwsBucketName(name);
        break;
      case 'gcp':
        _validateGcpBucketName(name);
        break;
      case 'azure':
        _validateAzureBucketName(name);
        break;
      default:
        throw ArgumentError('Unsupported provider: $provider');
    }
  }

  static void validateGcpDeploymentConfig({
    required String region,
    required String artifactRepository,
    String? runtimeTarget,
    String? serviceName,
    String? namespace,
  }) {
    if (!RegExp(r'^[a-z]+-[a-z0-9-]+[0-9]$').hasMatch(region)) {
      throw ArgumentError(
        'Invalid GCP region format (expected format: us-central1, europe-west1, etc.).',
      );
    }
    if (!RegExp(
      r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$',
    ).hasMatch(artifactRepository)) {
      throw ArgumentError(
        'Invalid Artifact Registry repository name. Use letters, digits, dots, underscores, or hyphens.',
      );
    }

    final target = (runtimeTarget ?? '').trim().toLowerCase().replaceAll(
      '-',
      '_',
    );
    if (target.isEmpty) {
      throw ArgumentError('Missing required field: runtimeTarget');
    }
    if (target != 'cloud_run' && target != 'gke') {
      throw ArgumentError('Invalid GCP runtime target. Use cloud_run or gke.');
    }

    final service = serviceName?.trim() ?? '';
    if (service.isNotEmpty &&
        !RegExp(r'^[a-z]([a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(service)) {
      throw ArgumentError(
        'Invalid Cloud Run service name. Use lowercase letters, digits, or hyphens, starting with a letter.',
      );
    }

    final ns = namespace?.trim() ?? '';
    if (target == 'gke' && ns.isEmpty) {
      throw ArgumentError('Missing required field for GKE: namespace');
    }
    if (target == 'gke' &&
        !RegExp(r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(ns)) {
      throw ArgumentError(
        'Invalid Kubernetes namespace. Use lowercase letters, digits, or hyphens.',
      );
    }
  }

  static void validateAwsDeploymentConfig({
    required String codebuildProject,
    required String ecrRepositoryUri,
    required String lambdaExecutionRoleArn,
    String? region,
  }) {
    final project = codebuildProject.trim();
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{1,254}$').hasMatch(project)) {
      throw ArgumentError(
        'Invalid CodeBuild project name. Use letters, digits, dots, underscores, or hyphens.',
      );
    }

    final ecr = ecrRepositoryUri.trim();
    final ecrMatch = RegExp(
      r'^(\d{12})\.dkr\.ecr\.([a-z]{2}-[a-z]+-\d)\.amazonaws\.com\/[a-z0-9]+(?:[._\/-][a-z0-9]+)*$',
    ).firstMatch(ecr);
    if (ecrMatch == null) {
      throw ArgumentError(
        'Invalid ECR repository URI. Use 123456789012.dkr.ecr.us-east-1.amazonaws.com/repository-name.',
      );
    }

    final expectedRegion = region?.trim();
    final ecrRegion = ecrMatch.group(2);
    if (expectedRegion != null &&
        expectedRegion.isNotEmpty &&
        ecrRegion != expectedRegion) {
      throw ArgumentError(
        'ECR repository region must match the connected AWS integration region.',
      );
    }

    final roleArn = lambdaExecutionRoleArn.trim();
    if (!RegExp(
      r'^arn:aws(?:-[a-z]+)?:iam::\d{12}:role\/[A-Za-z0-9+=,.@_\/-]+$',
    ).hasMatch(roleArn)) {
      throw ArgumentError(
        'Invalid Lambda execution role ARN. Use arn:aws:iam::123456789012:role/role-name.',
      );
    }
  }

  static void _validateAwsBucketName(String name) {
    if (name.length < 3 || name.length > 63) {
      throw ArgumentError('AWS bucket name must be 3–63 characters long.');
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9.-]*[a-z0-9]$').hasMatch(name)) {
      throw ArgumentError(
        'AWS bucket name must start/end with lowercase letter or digit and '
        'contain only lowercase letters, digits, dots, or hyphens.',
      );
    }
    if (RegExp(r'\.\.').hasMatch(name)) {
      throw ArgumentError('AWS bucket name must not contain consecutive dots.');
    }
    if (RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(name)) {
      throw ArgumentError(
        'AWS bucket name must not be formatted as an IP address.',
      );
    }
  }

  static void _validateGcpBucketName(String name) {
    if (name.length < 3 || name.length > 63) {
      throw ArgumentError('GCS bucket name must be 3–63 characters long.');
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]*[a-z0-9]$').hasMatch(name)) {
      throw ArgumentError(
        'GCS bucket name must start/end with lowercase letter or digit and '
        'contain only lowercase letters, digits, dots, hyphens, or underscores.',
      );
    }
    if (name.startsWith('goog')) {
      throw ArgumentError('GCS bucket name must not start with "goog".');
    }
    if (RegExp(r'google', caseSensitive: false).hasMatch(name)) {
      throw ArgumentError('GCS bucket name must not contain "google".');
    }
  }

  static void _validateAzureBucketName(String name) {
    if (name.length < 3 || name.length > 63) {
      throw ArgumentError('Azure container name must be 3–63 characters long.');
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9-]*[a-z0-9]$').hasMatch(name)) {
      throw ArgumentError(
        'Azure container name must start/end with lowercase letter or digit and '
        'contain only lowercase letters, digits, and hyphens.',
      );
    }
    if (RegExp(r'--').hasMatch(name)) {
      throw ArgumentError(
        'Azure container name must not contain consecutive hyphens.',
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Private helpers
  // ═══════════════════════════════════════════════════════════════════════════

  static void _requireNonEmpty(Map<String, dynamic> body, String field) {
    final v = body[field]?.toString() ?? '';
    if (v.isEmpty) throw ArgumentError('Missing required field: $field');
  }

  static void _validateAwsRegion(String region) {
    if (!RegExp(r'^[a-z]{2}-[a-z]+-\d$').hasMatch(region)) {
      throw ArgumentError(
        'Invalid AWS region format (expected format: us-east-1, eu-west-2, etc.).',
      );
    }
  }

  static void _validateResourceGroupName(String name) {
    if (name.isEmpty || name.length > 90) {
      throw ArgumentError('Resource group name must be 1–90 characters long.');
    }
    if (!RegExp(r'^[a-zA-Z0-9._()-]+$').hasMatch(name)) {
      throw ArgumentError(
        'Resource group name may only contain letters, digits, underscores, '
        'parentheses, hyphens, and periods.',
      );
    }
    if (name.endsWith('.')) {
      throw ArgumentError('Resource group name must not end with a period.');
    }
  }

  static String normalizeAzureLocation(String rawLocation) {
    final trimmed = rawLocation.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Azure location must not be empty if provided.');
    }

    final normalized = trimmed.toLowerCase().replaceAll(RegExp(r'[\s_]+'), '');
    if (!RegExp(r'^[a-z0-9]+$').hasMatch(normalized)) {
      throw ArgumentError(
        'Azure location must contain only letters, digits, spaces, or underscores.',
      );
    }

    return normalized;
  }

  static bool _looksLikeWorkloadIdentityId(String value) {
    return RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(value);
  }
}
