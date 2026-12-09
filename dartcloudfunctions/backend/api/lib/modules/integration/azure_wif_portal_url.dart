String buildAzurePortalTemplateDeploymentUrl({
  required String tenantId,
  required String templateUrl,
}) {
  final normalizedTenantId = tenantId.trim();
  if (normalizedTenantId.isEmpty) {
    throw ArgumentError('tenantId must not be empty.');
  }

  final normalizedTemplateUrl = templateUrl.trim();
  final uri = Uri.tryParse(normalizedTemplateUrl);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw ArgumentError('templateUrl must be an absolute URL.');
  }

  final encodedTemplateUrl = Uri.encodeComponent(normalizedTemplateUrl);
  return 'https://portal.azure.com/#@$normalizedTenantId/create/Microsoft.Template/uri/$encodedTemplateUrl';
}
