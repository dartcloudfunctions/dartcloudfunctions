Map<String, dynamic> normalizeAzureIntegrationConfig(
  Map<String, dynamic> rawConfig,
) {
  final config = Map<String, dynamic>.from(rawConfig);

  final subscriptionId = _pickString([
    config['subscriptionId'],
    config['subscription_id'],
  ]);
  final resourceGroup = _pickString([
    config['resourceGroup'],
    config['resource_group'],
  ]);
  final managedEnvironmentName = _pickString([
    config['managedEnvironmentName'],
    config['managed_environment_name'],
  ]);
  final acrName = _pickString([
    config['acrName'],
    config['acr_name'],
    _firstVerifiedResourceName(config, 'acr'),
  ]);
  final repository = _pickString([
    config['repository'],
    config['repository_name'],
    config['imageRepository'],
    config['image_repository'],
  ]);
  final appName = _pickString([
    config['appName'],
    config['app_name'],
    config['containerAppName'],
    config['container_app_name'],
    _firstVerifiedResourceName(config, 'appService'),
  ]);
  final tenantId = _pickString([config['tenantId'], config['tenant_id']]);
  final clientId = _pickString([config['clientId'], config['client_id']]);
  final federatedTokenFile = _pickString([
    config['azureFederatedTokenFile'],
    config['azure_federated_token_file'],
    config['federated_token_file'],
  ]);
  final normalizedRepository = (repository != null || appName != null)
      ? sanitizeAzureAcrRepositoryName(
          repository ?? appName,
          fallback: appName ?? 'dcf-function',
        )
      : null;

  _writeAlias(config, 'subscriptionId', 'subscription_id', subscriptionId);
  _writeAlias(config, 'resourceGroup', 'resource_group', resourceGroup);
  _writeAlias(
    config,
    'managedEnvironmentName',
    'managed_environment_name',
    managedEnvironmentName,
  );
  _writeAlias(config, 'acrName', 'acr_name', acrName);
  _writeAlias(config, 'tenantId', 'tenant_id', tenantId);
  _writeAlias(config, 'clientId', 'client_id', clientId);
  _writeAlias(
    config,
    'azureFederatedTokenFile',
    'azure_federated_token_file',
    federatedTokenFile,
  );
  if (normalizedRepository != null) {
    config['repository'] ??= normalizedRepository;
    config['repository_name'] ??= normalizedRepository;
    config['imageRepository'] ??= normalizedRepository;
    config['image_repository'] ??= normalizedRepository;
  }

  if (appName != null) {
    config['appName'] ??= appName;
    config['app_name'] ??= appName;
    config['containerAppName'] ??= appName;
    config['container_app_name'] ??= appName;
  }

  return config;
}

Map<String, dynamic> resolveAzureDeploymentTarget({
  required Map<String, dynamic> target,
  required Map<String, dynamic> metadata,
  required Map<String, dynamic> integrationConfig,
}) {
  final normalizedConfig = normalizeAzureIntegrationConfig(integrationConfig);
  final resolved = Map<String, dynamic>.from(target);

  final subscriptionId = _pickString([
    target['subscriptionId'],
    target['subscription_id'],
    metadata['subscriptionId'],
    metadata['subscription_id'],
    normalizedConfig['subscriptionId'],
    normalizedConfig['subscription_id'],
  ]);
  final resourceGroup = _pickString([
    target['resourceGroup'],
    target['resource_group'],
    metadata['resourceGroup'],
    metadata['resource_group'],
    normalizedConfig['resourceGroup'],
    normalizedConfig['resource_group'],
  ]);
  final managedEnvironmentName = _pickString([
    target['managedEnvironmentName'],
    target['managed_environment_name'],
    metadata['managedEnvironmentName'],
    metadata['managed_environment_name'],
    normalizedConfig['managedEnvironmentName'],
    normalizedConfig['managed_environment_name'],
  ]);
  final acrName = _pickString([
    target['acrName'],
    target['acr_name'],
    metadata['acrName'],
    metadata['acr_name'],
    normalizedConfig['acrName'],
    normalizedConfig['acr_name'],
  ]);
  final repository = _pickString([
    target['repository'],
    target['repository_name'],
    target['imageRepository'],
    target['image_repository'],
    metadata['repository'],
    metadata['repository_name'],
    metadata['imageRepository'],
    metadata['image_repository'],
    normalizedConfig['repository'],
    normalizedConfig['repository_name'],
    normalizedConfig['imageRepository'],
    normalizedConfig['image_repository'],
  ]);
  final appName = _pickString([
    target['appName'],
    target['app_name'],
    target['containerAppName'],
    target['container_app_name'],
    metadata['appName'],
    metadata['app_name'],
    metadata['containerAppName'],
    metadata['container_app_name'],
    normalizedConfig['appName'],
    normalizedConfig['app_name'],
    normalizedConfig['containerAppName'],
    normalizedConfig['container_app_name'],
  ]);

  if (subscriptionId != null) {
    resolved['subscriptionId'] ??= subscriptionId;
  }
  if (resourceGroup != null) {
    resolved['resourceGroup'] ??= resourceGroup;
  }
  if (managedEnvironmentName != null) {
    resolved['managedEnvironmentName'] ??= managedEnvironmentName;
  }
  if (acrName != null) {
    resolved['acrName'] ??= acrName;
  }
  if (repository != null) {
    final normalizedRepository = sanitizeAzureAcrRepositoryName(
      repository,
      fallback: appName ?? 'dcf-function',
    );
    resolved['repository'] ??= normalizedRepository;
    resolved['repository_name'] ??= normalizedRepository;
    resolved['imageRepository'] ??= normalizedRepository;
    resolved['image_repository'] ??= normalizedRepository;
  }
  if (appName != null) {
    resolved['appName'] ??= appName;
    resolved['containerAppName'] ??= appName;
    if (repository == null) {
      final normalizedRepository = sanitizeAzureAcrRepositoryName(
        appName,
        fallback: 'dcf-function',
      );
      resolved['repository'] ??= normalizedRepository;
      resolved['repository_name'] ??= normalizedRepository;
      resolved['imageRepository'] ??= normalizedRepository;
      resolved['image_repository'] ??= normalizedRepository;
    }
  }

  return resolved;
}

Map<String, dynamic> resolveAzureDeploymentAuth({
  required Map<String, dynamic> auth,
  required Map<String, dynamic> metadata,
  required Map<String, dynamic> integrationConfig,
}) {
  final normalizedConfig = normalizeAzureIntegrationConfig(integrationConfig);
  final resolved = Map<String, dynamic>.from(auth);

  final tenantId = _pickString([
    auth['tenantId'],
    auth['tenant_id'],
    metadata['tenantId'],
    metadata['tenant_id'],
    normalizedConfig['tenantId'],
    normalizedConfig['tenant_id'],
  ]);
  final clientId = _pickString([
    auth['clientId'],
    auth['client_id'],
    metadata['clientId'],
    metadata['client_id'],
    normalizedConfig['clientId'],
    normalizedConfig['client_id'],
  ]);
  final federatedTokenFile = resolveAzureFederatedTokenFile(
    auth: auth,
    metadata: metadata,
    integrationConfig: normalizedConfig,
  );

  if (tenantId != null) {
    resolved['tenantId'] ??= tenantId;
  }
  if (clientId != null) {
    resolved['clientId'] ??= clientId;
  }
  if (federatedTokenFile != null) {
    resolved['azureFederatedTokenFile'] ??= federatedTokenFile;
  }

  return resolved;
}

String? resolveAzureFederatedTokenFile({
  required Map<String, dynamic> auth,
  required Map<String, dynamic> metadata,
  required Map<String, dynamic> integrationConfig,
}) {
  final normalizedConfig = normalizeAzureIntegrationConfig(integrationConfig);
  return _pickString([
    auth['azureFederatedTokenFile'],
    auth['azure_federated_token_file'],
    metadata['azureFederatedTokenFile'],
    metadata['azure_federated_token_file'],
    metadata['AZURE_FEDERATED_TOKEN_FILE'],
    normalizedConfig['azureFederatedTokenFile'],
    normalizedConfig['azure_federated_token_file'],
    normalizedConfig['federated_token_file'],
  ]);
}

void _writeAlias(
  Map<String, dynamic> config,
  String camelKey,
  String snakeKey,
  String? value,
) {
  if (value == null) {
    return;
  }
  config[camelKey] ??= value;
  config[snakeKey] ??= value;
}

String? _firstVerifiedResourceName(
  Map<String, dynamic> config,
  String resourceKey,
) {
  final verifiedResources = _asMap(config['verified_resources']);
  final resource = _asMap(verifiedResources[resourceKey]);
  final names = resource['names'];
  if (names is! List) {
    return null;
  }
  return _pickString(names);
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
  return <String, dynamic>{};
}

String? _pickString(List<dynamic> values) {
  for (final value in values) {
    if (value == null) {
      continue;
    }
    final stringValue = value.toString().trim();
    if (stringValue.isNotEmpty) {
      return stringValue;
    }
  }
  return null;
}

String sanitizeAzureAcrRepositoryName(
  String? value, {
  String fallback = 'dcf-function',
}) {
  String sanitize(String input) {
    var result = input.trim().toLowerCase();
    result = result.replaceAll(RegExp(r'[^a-z0-9._-]+'), '-');
    result = result.replaceAll(RegExp(r'[-._]{2,}'), '-');
    result = result.replaceAll(RegExp(r'^[-._]+'), '');
    result = result.replaceAll(RegExp(r'[-._]+$'), '');
    if (result.length > 128) {
      result = result.substring(0, 128);
      result = result.replaceAll(RegExp(r'[-._]+$'), '');
    }
    return result;
  }

  final sanitized = sanitize(value ?? '');
  if (sanitized.isNotEmpty) {
    return sanitized;
  }

  final fallbackValue = sanitize(fallback);
  return fallbackValue.isEmpty ? 'dcf-function' : fallbackValue;
}
