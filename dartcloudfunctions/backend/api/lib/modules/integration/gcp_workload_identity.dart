final class GcpWorkloadIdentitySettings {
  final String audience;
  final String providerResource;
  final String projectNumber;
  final String pool;
  final String provider;

  const GcpWorkloadIdentitySettings({
    required this.audience,
    required this.providerResource,
    required this.projectNumber,
    required this.pool,
    required this.provider,
  });

  Map<String, dynamic> toConfigJson() => {
    'workload_identity_audience': audience,
    'workload_identity_provider_resource': providerResource,
    'workload_identity_project_number': projectNumber,
    'workload_identity_pool': pool,
    'workload_identity_provider': provider,
  };
}

String buildGcpStsAudience({Map<String, dynamic>? source}) {
  return resolveGcpWorkloadIdentitySettings(source: source).audience;
}

GcpWorkloadIdentitySettings resolveGcpWorkloadIdentitySettings({
  Map<String, dynamic>? source,
}) {
  final explicitAudience =
      _pickString(source, const [
        'workloadIdentityAudience',
        'workload_identity_audience',
        'gcpStsAudience',
      ]);
  if (explicitAudience != null && explicitAudience.isNotEmpty) {
    return _settingsFromProviderPath(
      _normalizeGcpProviderResource(
        explicitAudience,
        fieldName: 'workloadIdentityAudience',
      ),
    );
  }

  final explicitProviderResource =
      _pickString(source, const [
        'workloadIdentityProviderResource',
        'workload_identity_provider_resource',
      ]);
  if (explicitProviderResource != null && explicitProviderResource.isNotEmpty) {
    return _settingsFromProviderPath(
      _normalizeGcpProviderResource(
        explicitProviderResource,
        fieldName: 'workloadIdentityProviderResource',
      ),
    );
  }

  final rawProvider =
      _pickString(source, const [
        'workloadIdentityProvider',
        'workload_identity_provider',
      ]);
  if (rawProvider != null &&
      rawProvider.isNotEmpty &&
      _looksLikeGcpProviderPath(_stripGcpAudiencePrefix(rawProvider))) {
    return _settingsFromProviderPath(
      _normalizeGcpProviderResource(
        rawProvider,
        fieldName: 'workloadIdentityProvider',
      ),
    );
  }

  final rawPool =
      _pickString(source, const [
        'workloadIdentityPool',
        'workload_identity_pool',
      ]);
  if (rawPool != null &&
      rawPool.isNotEmpty &&
      _looksLikeGcpProviderPath(_stripGcpAudiencePrefix(rawPool))) {
    return _settingsFromProviderPath(
      _normalizeGcpProviderResource(rawPool, fieldName: 'workloadIdentityPool'),
    );
  }

  final projectNumber =
      _pickString(source, const [
        'workloadIdentityProjectNumber',
        'workload_identity_project_number',
      ]) ??
      '';
  final pool = rawPool ?? '';
  final provider = rawProvider ?? '';

  final providerResource = _resolveGcpWorkloadIdentityProviderPath(
    projectNumber: projectNumber,
    pool: pool,
    provider: provider,
  );
  return _settingsFromProviderPath(providerResource);
}

GcpWorkloadIdentitySettings _settingsFromProviderPath(String providerResource) {
  final parsed = _parseGcpProviderResource(providerResource);
  if (parsed == null) {
    throw Exception(
      'GCP workload identity provider must be a full provider resource name.',
    );
  }

  return GcpWorkloadIdentitySettings(
    audience: '//iam.googleapis.com/$providerResource',
    providerResource: providerResource,
    projectNumber: parsed.projectNumber,
    pool: parsed.pool,
    provider: parsed.provider,
  );
}

String _resolveGcpWorkloadIdentityProviderPath({
  required String projectNumber,
  required String pool,
  required String provider,
}) {
  final normalizedProvider = _stripGcpAudiencePrefix(provider);
  if (normalizedProvider.startsWith('projects/')) {
    if (!_looksLikeGcpProviderPath(normalizedProvider)) {
      throw Exception(
        'workloadIdentityProvider must reference a workload identity provider resource.',
      );
    }
    return normalizedProvider;
  }

  final normalizedPool = _stripGcpAudiencePrefix(pool);
  if (normalizedPool.startsWith('projects/')) {
    if (_looksLikeGcpProviderPath(normalizedPool)) {
      return normalizedPool;
    }
    if (!_looksLikeGcpPoolPath(normalizedPool)) {
      throw Exception(
        'workloadIdentityPool must reference a workload identity pool resource.',
      );
    }
    if (normalizedProvider.isEmpty) {
      throw Exception(
        'workloadIdentityProvider is required when workloadIdentityPool does not include a provider path.',
      );
    }
    return '$normalizedPool/providers/'
        '${_validateGcpWorkloadIdentityId(normalizedProvider, 'workloadIdentityProvider')}';
  }

  if (projectNumber.isEmpty || pool.isEmpty || provider.isEmpty) {
    throw Exception(
      'Missing GCP Workload Identity configuration. Provide workloadIdentityAudience or all of workloadIdentityProjectNumber, workloadIdentityPool, and workloadIdentityProvider.',
    );
  }
  if (!RegExp(r'^\d+$').hasMatch(projectNumber)) {
    throw Exception(
      'workloadIdentityProjectNumber must be the numeric project number of the identity-host project.',
    );
  }

  return 'projects/$projectNumber/locations/global/workloadIdentityPools/'
      '${_validateGcpWorkloadIdentityId(pool, 'workloadIdentityPool')}/providers/'
      '${_validateGcpWorkloadIdentityId(provider, 'workloadIdentityProvider')}';
}

String _normalizeGcpProviderResource(
  String rawAudience, {
  required String fieldName,
}) {
  final normalized = _stripGcpAudiencePrefix(rawAudience);
  if (!_looksLikeGcpProviderPath(normalized)) {
    throw Exception(
      '$fieldName must be the full workload identity provider resource name.',
    );
  }
  return normalized;
}

String _stripGcpAudiencePrefix(String raw) {
  return raw.trim().replaceFirst(RegExp(r'^//iam\.googleapis\.com/'), '');
}

bool _looksLikeGcpPoolPath(String value) {
  return RegExp(
    r'^projects/\d+/locations/global/workloadIdentityPools/[A-Za-z0-9._-]+$',
  ).hasMatch(value);
}

bool _looksLikeGcpProviderPath(String value) {
  return RegExp(
    r'^projects/\d+/locations/global/workloadIdentityPools/[A-Za-z0-9._-]+/providers/[A-Za-z0-9._-]+$',
  ).hasMatch(value);
}

String _validateGcpWorkloadIdentityId(String value, String fieldName) {
  final trimmed = value.trim();
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(trimmed)) {
    throw Exception(
      '$fieldName must be a workload identity pool/provider ID, not "$value".',
    );
  }
  return trimmed;
}

String? _pickString(Map<String, dynamic>? source, List<String> keys) {
  if (source == null) {
    return null;
  }
  for (final key in keys) {
    final raw = source[key];
    if (raw == null) {
      continue;
    }
    final value = raw.toString().trim();
    if (value.isNotEmpty) {
      return value;
    }
  }
  return null;
}

final class _ParsedGcpProviderResource {
  final String projectNumber;
  final String pool;
  final String provider;

  const _ParsedGcpProviderResource({
    required this.projectNumber,
    required this.pool,
    required this.provider,
  });
}

_ParsedGcpProviderResource? _parseGcpProviderResource(String value) {
  final match = RegExp(
    r'^projects/(\d+)/locations/global/workloadIdentityPools/([A-Za-z0-9._-]+)/providers/([A-Za-z0-9._-]+)$',
  ).firstMatch(value);
  if (match == null) {
    return null;
  }

  return _ParsedGcpProviderResource(
    projectNumber: match.group(1)!,
    pool: match.group(2)!,
    provider: match.group(3)!,
  );
}
