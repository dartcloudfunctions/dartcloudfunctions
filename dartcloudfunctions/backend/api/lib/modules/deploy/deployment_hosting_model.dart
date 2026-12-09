String normalizeDeploymentHostingModel({
  required String? provider,
  String? requestedHostingModel,
}) {
  final normalizedProvider = provider?.trim().toLowerCase();
  final requested = requestedHostingModel?.trim();

  if (requested != null && requested.isNotEmpty) {
    if (normalizedProvider == 'azure' &&
        requested.toLowerCase() == 'aca_functionapp') {
      return 'app_service_container';
    }
    return requested;
  }

  switch (normalizedProvider) {
    case 'azure':
      return 'app_service_container';
    case 'aws':
      return 'lambda';
    case 'gcp':
      return '';
    default:
      return requested ?? '';
  }
}
