import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dartcloudfunctions_api/modules/integration/aws_oidc_credentials.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_impersonation_service.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/gcp_storage_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:mime/mime.dart';

final class StorageOperationException implements Exception {
  final int statusCode;
  final String code;
  final String provider;
  final String operation;
  final String message;

  const StorageOperationException({
    required this.statusCode,
    required this.code,
    required this.provider,
    required this.operation,
    required this.message,
  });

  @override
  String toString() => message;
}

StorageOperationException buildAzureBlobStorageException({
  required String operation,
  required String storageAccountName,
  required String containerName,
  required http.Response response,
}) {
  final errorBody = _sanitizeAzureStorageErrorBody(response.body);
  final azureErrorCode = _extractAzureStorageErrorCode(errorBody);

  if (response.statusCode == 403 &&
      azureErrorCode == 'AuthorizationPermissionMismatch') {
    return StorageOperationException(
      statusCode: 403,
      code: 'AZURE_BLOB_PERMISSION_DENIED',
      provider: 'azure',
      operation: operation,
      message:
          'Azure Blob $operation failed: insufficient Azure Blob data-plane '
          'permissions for storage account "$storageAccountName" container '
          '"$containerName". Grant "Storage Blob Data Contributor" to the '
          'configured Azure identity. Azure code: AuthorizationPermissionMismatch.',
    );
  }

  final suffix = errorBody.isEmpty ? '' : ' $errorBody';
  return StorageOperationException(
    statusCode: response.statusCode >= 400 && response.statusCode < 600
        ? response.statusCode
        : 500,
    code: azureErrorCode ?? 'AZURE_BLOB_OPERATION_FAILED',
    provider: 'azure',
    operation: operation,
    message: 'Azure Blob $operation failed: ${response.statusCode}$suffix',
  );
}

String _sanitizeAzureStorageErrorBody(String value) {
  return value.replaceAll('\uFEFF', '').replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _extractAzureStorageErrorCode(String value) {
  final xmlCode = RegExp(
    r'<Code>([^<]+)</Code>',
    caseSensitive: false,
  ).firstMatch(value)?.group(1)?.trim();
  if (xmlCode != null && xmlCode.isNotEmpty) {
    return xmlCode;
  }

  if (value.contains('AuthorizationPermissionMismatch')) {
    return 'AuthorizationPermissionMismatch';
  }

  return null;
}

class FileUploadService {
  final GCPStorageService _gcpStorageService;
  final ProjectIntegrationRepository _integrationRepository;
  final CredentialEncryption _encryption;
  final AzureEntraTokenService _azureTokenService;
  final http.Client _httpClient;
  final GcpImpersonationService _gcpImpersonationService;
  final AwsOidcCredentialProvider _awsOidcCredentialProvider;

  FileUploadService(
    this._gcpStorageService,
    this._integrationRepository,
    this._encryption,
    this._azureTokenService, {
    http.Client? httpClient,
    GcpImpersonationService? gcpImpersonationService,
    AwsOidcCredentialProvider? awsOidcCredentialProvider,
  }) : _httpClient = httpClient ?? http.Client(),
       _gcpImpersonationService =
           gcpImpersonationService ??
           GcpImpersonationService(httpClient: httpClient),
       _awsOidcCredentialProvider =
           awsOidcCredentialProvider ??
           AwsOidcCredentialProvider(httpClient: httpClient);

  Future<Map<String, dynamic>> uploadCodeFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
  }) async {
    if (!fileName.endsWith('.dart')) {
      throw Exception('Only Dart files (.dart) are allowed for code upload');
    }

    if (content.isEmpty) {
      throw Exception('File content cannot be empty');
    }

    if (!content.contains('void') &&
        !content.contains('class') &&
        !content.contains('import')) {
      print('Warning: Dart file might not contain typical Dart structure');
    }

    return _uploadTextFile(
      provider: provider,
      bucketName: bucketName,
      projectId: projectId,
      userId: userId,
      fileName: fileName,
      content: content,
      type: 'dart_code',
    );
  }

  Future<Map<String, dynamic>> uploadDockerFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
  }) async {
    if (fileName != 'Dockerfile' && !fileName.endsWith('.dockerfile')) {
      throw Exception('Only Dockerfiles are allowed for Docker upload');
    }

    if (content.isEmpty) {
      throw Exception('Dockerfile content cannot be empty');
    }

    if (!content.contains('FROM')) {
      throw Exception(
        'Invalid Dockerfile structure - must contain FROM instruction',
      );
    }

    return _uploadTextFile(
      provider: provider,
      bucketName: bucketName,
      projectId: projectId,
      userId: userId,
      fileName: fileName,
      content: content,
      type: 'dockerfile',
    );
  }

  Future<Map<String, dynamic>> uploadYamlFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
  }) async {
    if (!fileName.endsWith('.yaml') && !fileName.endsWith('.yml')) {
      throw Exception(
        'Only YAML files (.yaml, .yml) are allowed for YAML upload',
      );
    }

    if (content.isEmpty) {
      throw Exception('YAML content cannot be empty');
    }

    if (!content.contains(':') && !content.contains('-')) {
      throw Exception('Invalid YAML structure');
    }

    if ((fileName == 'pubspec.yaml' || fileName == 'pubspec.yml') &&
        (!content.contains('name:') || !content.contains('dependencies:'))) {
      throw Exception('pubspec.yaml must contain name and dependencies fields');
    }

    return _uploadTextFile(
      provider: provider,
      bucketName: bucketName,
      projectId: projectId,
      userId: userId,
      fileName: fileName,
      content: content,
      type: 'yaml_config',
    );
  }

  Future<Map<String, dynamic>> uploadLogFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
  }) async {
    if (content.isEmpty) {
      throw Exception('Log content cannot be empty');
    }

    return _uploadTextFile(
      provider: provider,
      bucketName: bucketName,
      projectId: projectId,
      userId: userId,
      fileName: fileName,
      content: content,
      type: 'log_file',
    );
  }

  Future<String> getFile({
    String? provider,
    String? bucketName,
    String? projectId,
    required String filePath,
  }) async {
    if (projectId == null || projectId.trim().isEmpty) {
      if (bucketName == null || bucketName.trim().isEmpty) {
        throw Exception(
          'projectId is required for provider-aware file reads. '
          'For legacy GCP reads, provide bucketName explicitly.',
        );
      }
      return _gcpStorageService.getFile(
        bucketName: bucketName.trim(),
        filePath: filePath,
      );
    }

    final target = await _resolveStorageTarget(
      projectId: projectId,
      requestedProvider: provider,
      requestedBucketName: bucketName,
    );

    switch (target.provider) {
      case 'gcp':
        return _getFromGcp(target: target, filePath: filePath);
      case 'aws':
        return _getFromAws(target: target, filePath: filePath);
      case 'azure':
        return _getFromAzure(target: target, filePath: filePath);
      default:
        throw Exception('Unsupported storage provider: ${target.provider}');
    }
  }

  Future<Map<String, dynamic>> uploadMultipleFiles({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required Map<String, String> files,
  }) async {
    final results = <String, Map<String, dynamic>>{};

    for (final entry in files.entries) {
      final fileName = entry.key;
      final content = entry.value;

      try {
        if (fileName.endsWith('.dart')) {
          results[fileName] = await uploadCodeFile(
            provider: provider,
            bucketName: bucketName,
            projectId: projectId,
            userId: userId,
            fileName: fileName,
            content: content,
          );
        } else if (fileName == 'Dockerfile' ||
            fileName.endsWith('.dockerfile')) {
          results[fileName] = await uploadDockerFile(
            provider: provider,
            bucketName: bucketName,
            projectId: projectId,
            userId: userId,
            fileName: fileName,
            content: content,
          );
        } else if (fileName.endsWith('.yaml') || fileName.endsWith('.yml')) {
          results[fileName] = await uploadYamlFile(
            provider: provider,
            bucketName: bucketName,
            projectId: projectId,
            userId: userId,
            fileName: fileName,
            content: content,
          );
        } else if (fileName.endsWith('.log') || fileName.endsWith('.txt')) {
          results[fileName] = await uploadLogFile(
            provider: provider,
            bucketName: bucketName,
            projectId: projectId,
            userId: userId,
            fileName: fileName,
            content: content,
          );
        } else {
          results[fileName] = {
            'error': 'Unsupported file type: $fileName',
            'fileName': fileName,
          };
        }
      } catch (e) {
        results[fileName] = {'error': e.toString(), 'fileName': fileName};
      }
    }

    return {
      'results': results,
      'totalFiles': files.length,
      'successfulUploads': results.values
          .where((result) => !result.containsKey('error'))
          .length,
      'failedUploads': results.values
          .where((result) => result.containsKey('error'))
          .length,
    };
  }

  Future<void> deleteFunctionArtifacts(FunctionModel function) async {
    final artifactPaths = <String>{
      function.codeFile.trim(),
      function.dockerFile.trim(),
      function.pubspecYamlFile.trim(),
    }.where((path) => path.isNotEmpty && _looksLikeStoragePath(path)).toList();

    if (artifactPaths.isEmpty) {
      return;
    }

    final failures = <String>[];
    for (final artifactPath in artifactPaths) {
      try {
        await deleteStoredArtifact(
          projectId: function.projectId,
          storagePath: artifactPath,
        );
      } catch (e) {
        failures.add('$artifactPath -> $e');
      }
    }

    if (failures.isNotEmpty) {
      throw Exception(
        'Failed to clean up one or more function artifacts: ${failures.join('; ')}',
      );
    }
  }

  Future<void> deleteStoredArtifact({
    required String projectId,
    required String storagePath,
  }) async {
    final descriptor = _parseStorageDescriptor(storagePath);
    if (descriptor == null) {
      return;
    }

    switch (descriptor.provider) {
      case 'gcp':
        await _deleteFromGcp(projectId: projectId, descriptor: descriptor);
        return;
      case 'aws':
        await _deleteFromAws(projectId: projectId, descriptor: descriptor);
        return;
      case 'azure':
        await _deleteFromAzure(projectId: projectId, descriptor: descriptor);
        return;
      default:
        throw Exception(
          'Unsupported storage provider for delete: ${descriptor.provider}',
        );
    }
  }

  Future<Map<String, dynamic>> _uploadTextFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
    required String type,
  }) async {
    final target = await _resolveStorageTarget(
      projectId: projectId,
      requestedProvider: provider,
      requestedBucketName: bucketName,
    );
    final objectPath = _generateFilePath(projectId, userId, fileName);

    final storagePath = switch (target.provider) {
      'gcp' => await _uploadToGcp(
        target: target,
        fileName: fileName,
        objectPath: objectPath,
        content: content,
      ),
      'aws' => await _uploadToAws(
        target: target,
        fileName: fileName,
        objectPath: objectPath,
        content: content,
      ),
      'azure' => await _uploadToAzure(
        target: target,
        fileName: fileName,
        objectPath: objectPath,
        content: content,
      ),
      _ => throw Exception('Unsupported storage provider: ${target.provider}'),
    };

    return {
      'provider': target.provider,
      'bucketName': target.bucketName,
      if (target.storageAccountName != null)
        'storageAccountName': target.storageAccountName,
      'fileName': fileName,
      'storagePath': storagePath,
      if (target.provider == 'gcp') 'gcsPath': storagePath,
      'projectId': projectId,
      'size': content.length,
      'uploadedBy': userId,
      'type': type,
      'uploadedAt': DateTime.now().toUtc().toIso8601String(),
    };
  }

  Future<_ResolvedStorageTarget> _resolveStorageTarget({
    required String projectId,
    String? requestedProvider,
    String? requestedBucketName,
  }) async {
    final trimmedProvider = requestedProvider?.trim().toLowerCase();
    final trimmedBucket = requestedBucketName?.trim();
    final integrations = await _integrationRepository.getIntegrationsByProject(
      projectId,
    );

    final connected = integrations.where((integration) {
      return integration.isConnected &&
          (integration.config?['bucket_name']?.toString().trim().isNotEmpty ??
              false);
    }).toList();

    if (trimmedProvider != null && trimmedProvider.isNotEmpty) {
      Integration? selected;
      for (final integration in integrations) {
        if (integration.provider.toLowerCase() == trimmedProvider &&
            integration.isConnected) {
          selected = integration;
          break;
        }
      }
      if (selected == null) {
        throw Exception(
          'No connected $trimmedProvider integration found for project "$projectId".',
        );
      }
      final effectiveBucket =
          (trimmedBucket?.isNotEmpty == true
              ? trimmedBucket
              : selected.config?['bucket_name']?.toString().trim()) ??
          '';
      if (effectiveBucket.isEmpty) {
        throw Exception(
          'Connected $trimmedProvider integration is missing bucket/container configuration.',
        );
      }
      return _ResolvedStorageTarget.fromIntegration(
        integration: selected,
        bucketName: effectiveBucket,
      );
    }

    if (connected.length == 1) {
      final selected = connected.single;
      final effectiveBucket =
          (trimmedBucket?.isNotEmpty == true
              ? trimmedBucket
              : selected.config?['bucket_name']?.toString().trim()) ??
          '';
      return _ResolvedStorageTarget.fromIntegration(
        integration: selected,
        bucketName: effectiveBucket,
      );
    }

    if (connected.length > 1) {
      throw Exception(
        'Multiple connected storage integrations exist for this project. '
        'Specify provider explicitly.',
      );
    }

    if (trimmedBucket != null && trimmedBucket.isNotEmpty) {
      return _ResolvedStorageTarget(
        provider: 'gcp',
        bucketName: trimmedBucket,
        config: const <String, dynamic>{},
        integration: null,
      );
    }

    throw Exception(
      'No connected storage integration with a configured bucket/container was found for this project.',
    );
  }

  Future<String> _uploadToGcp({
    required _ResolvedStorageTarget target,
    required String fileName,
    required String objectPath,
    required String content,
  }) async {
    if (target.integration == null || target.config.isEmpty) {
      return _gcpStorageService.uploadFile(
        bucketName: target.bucketName,
        fileName: fileName,
        content: content,
        projectId: '',
        userId: '',
        objectPath: objectPath,
      );
    }

    final cfg = target.config;
    final serviceAccountEmail =
        cfg['service_account_email']?.toString().trim() ?? '';
    if (serviceAccountEmail.isEmpty) {
      throw Exception(
        'Connected GCP integration must use Workload Identity Federation and '
        'include service_account_email.',
      );
    }

    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: cfg,
        );
    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    final uploadUri = Uri.parse(
      'https://storage.googleapis.com/upload/storage/v1/b/'
      '${Uri.encodeComponent(target.bucketName)}/o'
      '?uploadType=media&name=${Uri.encodeQueryComponent(objectPath)}',
    );
    final response = await _httpClient.post(
      uploadUri,
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer ${accessToken.accessToken}',
        HttpHeaders.contentTypeHeader: mimeType,
      },
      body: utf8.encode(content),
    );

    if (response.statusCode != 200) {
      throw Exception(
        'GCP Storage upload failed: ${response.statusCode} ${response.body}',
      );
    }

    return 'gs://${target.bucketName}/$objectPath';
  }

  Future<void> _deleteFromGcp({
    required String projectId,
    required _StoragePathDescriptor descriptor,
  }) async {
    final bucketName = descriptor.bucketName!;
    final objectPath = descriptor.objectPath;
    final integrations = await _integrationRepository.getIntegrationsByProject(
      projectId,
    );
    Integration? selected;
    for (final integration in integrations) {
      final configuredBucket =
          integration.config?['bucket_name']?.toString().trim() ?? '';
      if (integration.provider.toLowerCase() == 'gcp' &&
          integration.isConnected &&
          (configuredBucket.isEmpty || configuredBucket == bucketName)) {
        selected = integration;
        break;
      }
    }

    if (selected == null) {
      await _gcpStorageService.deleteFile(
        bucketName: bucketName,
        filePath: objectPath,
      );
      return;
    }

    final cfg = selected.config ?? const <String, dynamic>{};
    final serviceAccountEmail =
        cfg['service_account_email']?.toString().trim() ?? '';
    if (serviceAccountEmail.isEmpty) {
      throw Exception(
        'Connected GCP integration must use Workload Identity Federation and '
        'include service_account_email.',
      );
    }

    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: cfg,
        );
    final response = await _httpClient.delete(
      Uri.parse(
        'https://storage.googleapis.com/storage/v1/b/'
        '${Uri.encodeComponent(bucketName)}/o/'
        '${Uri.encodeComponent(objectPath)}',
      ),
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer ${accessToken.accessToken}',
      },
    );

    if (response.statusCode != 204) {
      throw Exception(
        'GCP Storage delete failed: ${response.statusCode} ${response.body}',
      );
    }
  }

  Future<String> _uploadToAws({
    required _ResolvedStorageTarget target,
    required String fileName,
    required String objectPath,
    required String content,
  }) async {
    final cfg = target.config;
    final region = AwsOidcCredentialProvider.resolveRegion(cfg);

    if (cfg['auth_type']?.toString().trim() != 'oidc_web_identity' ||
        AwsOidcCredentialProvider.resolveRoleArn(cfg) == null ||
        region == null) {
      throw Exception(
        'Connected AWS integration must use OIDC (role_arn, region, oidc_token_path).',
      );
    }

    final credentials = await _awsOidcCredentialProvider
        .assumeRoleWithWebIdentity(config: cfg, roleSessionName: 'dcf-upload');
    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    final payloadBytes = utf8.encode(content);
    final payloadHash = sha256.convert(payloadBytes).toString();
    final host = '${target.bucketName}.s3.$region.amazonaws.com';
    final canonicalUri = AwsOidcCredentialProvider.canonicalUri(objectPath);
    final headers = AwsOidcCredentialProvider.buildAwsSigV4Headers(
      method: 'PUT',
      host: host,
      canonicalUri: canonicalUri,
      region: region,
      service: 's3',
      payloadHash: payloadHash,
      credentials: credentials,
      contentType: mimeType,
    );

    final response = await _httpClient.put(
      Uri.parse('https://$host$canonicalUri'),
      headers: headers,
      body: payloadBytes,
    );

    if (response.statusCode != 200) {
      throw Exception(
        'AWS S3 upload failed: ${response.statusCode} ${response.body}',
      );
    }

    return 's3://${target.bucketName}/$objectPath';
  }

  Future<void> _deleteFromAws({
    required String projectId,
    required _StoragePathDescriptor descriptor,
  }) async {
    final integrations = await _integrationRepository.getIntegrationsByProject(
      projectId,
    );
    Integration? selected;
    for (final integration in integrations) {
      if (integration.provider.toLowerCase() == 'aws' &&
          integration.isConnected) {
        selected = integration;
        break;
      }
    }

    if (selected == null) {
      throw Exception(
        'No connected AWS integration found for project "$projectId".',
      );
    }

    final cfg = selected.config ?? const <String, dynamic>{};
    final region = AwsOidcCredentialProvider.resolveRegion(cfg);

    if (cfg['auth_type']?.toString().trim() != 'oidc_web_identity' ||
        AwsOidcCredentialProvider.resolveRoleArn(cfg) == null ||
        region == null) {
      throw Exception(
        'Connected AWS integration must use OIDC (role_arn, region, oidc_token_path).',
      );
    }

    final credentials = await _awsOidcCredentialProvider
        .assumeRoleWithWebIdentity(config: cfg, roleSessionName: 'dcf-delete');
    const payloadHash = 'UNSIGNED-PAYLOAD';
    final host = '${descriptor.bucketName}.s3.$region.amazonaws.com';
    final canonicalUri = AwsOidcCredentialProvider.canonicalUri(
      descriptor.objectPath,
    );
    final headers = AwsOidcCredentialProvider.buildAwsSigV4Headers(
      method: 'DELETE',
      host: host,
      canonicalUri: canonicalUri,
      region: region,
      service: 's3',
      payloadHash: payloadHash,
      credentials: credentials,
    );

    final response = await _httpClient.delete(
      Uri.parse('https://$host$canonicalUri'),
      headers: headers,
    );

    if (response.statusCode != 204) {
      throw Exception(
        'AWS S3 delete failed: ${response.statusCode} ${response.body}',
      );
    }
  }

  Future<String> _uploadToAzure({
    required _ResolvedStorageTarget target,
    required String fileName,
    required String objectPath,
    required String content,
  }) async {
    final storageAccountName = target.storageAccountName;
    if (storageAccountName == null || storageAccountName.isEmpty) {
      throw Exception(
        'Connected Azure integration is missing storage_account_name.',
      );
    }

    final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';
    final bytes = utf8.encode(content);
    final token = await _resolveAzureStorageToken(target.config);
    final uri = Uri.https(
      '$storageAccountName.blob.core.windows.net',
      '/${target.bucketName}/${_azurePath(objectPath)}',
    );
    final response = await _httpClient.put(
      uri,
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer $token',
        HttpHeaders.contentTypeHeader: mimeType,
        'x-ms-blob-type': 'BlockBlob',
        'x-ms-date': HttpDate.format(DateTime.now().toUtc()),
        'x-ms-version': '2023-11-03',
      },
      body: bytes,
    );

    if (response.statusCode != 201) {
      throw buildAzureBlobStorageException(
        operation: 'upload',
        storageAccountName: storageAccountName,
        containerName: target.bucketName,
        response: response,
      );
    }

    return uri.toString();
  }

  Future<void> _deleteFromAzure({
    required String projectId,
    required _StoragePathDescriptor descriptor,
  }) async {
    final integrations = await _integrationRepository.getIntegrationsByProject(
      projectId,
    );
    Integration? selected;
    for (final integration in integrations) {
      final config = integration.config ?? const <String, dynamic>{};
      final storageAccountName =
          config['storage_account_name']?.toString().trim() ?? '';
      if (integration.provider.toLowerCase() == 'azure' &&
          integration.isConnected &&
          storageAccountName == descriptor.storageAccountName) {
        selected = integration;
        break;
      }
    }

    if (selected == null) {
      throw Exception(
        'No connected Azure integration found for storage account "${descriptor.storageAccountName}".',
      );
    }

    final token = await _resolveAzureStorageToken(
      selected.config ?? const <String, dynamic>{},
    );
    final response = await _httpClient.delete(
      Uri.https(
        '${descriptor.storageAccountName}.blob.core.windows.net',
        '/${descriptor.bucketName}/${_azurePath(descriptor.objectPath)}',
      ),
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer $token',
        'x-ms-date': HttpDate.format(DateTime.now().toUtc()),
        'x-ms-version': '2023-11-03',
      },
    );

    if (response.statusCode != 202) {
      throw Exception(
        'Azure Blob delete failed: ${response.statusCode} ${response.body}',
      );
    }
  }

  Future<String> _getFromGcp({
    required _ResolvedStorageTarget target,
    required String filePath,
  }) async {
    final objectPath = _normalizeObjectPath(filePath);

    if (target.integration == null || target.config.isEmpty) {
      return _gcpStorageService.getFile(
        bucketName: target.bucketName,
        filePath: objectPath,
      );
    }

    final cfg = target.config;
    final serviceAccountEmail =
        cfg['service_account_email']?.toString().trim() ?? '';
    if (serviceAccountEmail.isEmpty) {
      throw Exception(
        'Connected GCP integration must use Workload Identity Federation and '
        'include service_account_email.',
      );
    }

    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: cfg,
        );
    final response = await _httpClient.get(
      Uri.parse(
        'https://storage.googleapis.com/storage/v1/b/'
        '${Uri.encodeComponent(target.bucketName)}/o/'
        '${Uri.encodeComponent(objectPath)}?alt=media',
      ),
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer ${accessToken.accessToken}',
      },
    );

    if (response.statusCode != 200) {
      throw Exception(
        'GCP Storage read failed: ${response.statusCode} ${response.body}',
      );
    }

    return response.body;
  }

  Future<String> _getFromAws({
    required _ResolvedStorageTarget target,
    required String filePath,
  }) async {
    final cfg = target.config;
    final region = AwsOidcCredentialProvider.resolveRegion(cfg);

    if (cfg['auth_type']?.toString().trim() != 'oidc_web_identity' ||
        AwsOidcCredentialProvider.resolveRoleArn(cfg) == null ||
        region == null) {
      throw Exception(
        'Connected AWS integration must use OIDC (role_arn, region, oidc_token_path).',
      );
    }

    final credentials = await _awsOidcCredentialProvider
        .assumeRoleWithWebIdentity(config: cfg, roleSessionName: 'dcf-read');
    final objectPath = _normalizeObjectPath(filePath);
    final payloadHash = 'UNSIGNED-PAYLOAD';
    final host = '${target.bucketName}.s3.$region.amazonaws.com';
    final canonicalUri = AwsOidcCredentialProvider.canonicalUri(objectPath);
    final headers = AwsOidcCredentialProvider.buildAwsSigV4Headers(
      method: 'GET',
      host: host,
      canonicalUri: canonicalUri,
      region: region,
      service: 's3',
      payloadHash: payloadHash,
      credentials: credentials,
    );

    final response = await _httpClient.get(
      Uri.parse('https://$host$canonicalUri'),
      headers: headers,
    );

    if (response.statusCode != 200) {
      throw Exception(
        'AWS S3 read failed: ${response.statusCode} ${response.body}',
      );
    }

    return response.body;
  }

  Future<String> _getFromAzure({
    required _ResolvedStorageTarget target,
    required String filePath,
  }) async {
    final storageAccountName = target.storageAccountName;
    if (storageAccountName == null || storageAccountName.isEmpty) {
      throw Exception(
        'Connected Azure integration is missing storage_account_name.',
      );
    }

    final token = await _resolveAzureStorageToken(target.config);
    final objectPath = _normalizeObjectPath(filePath);
    final response = await _httpClient.get(
      Uri.https(
        '$storageAccountName.blob.core.windows.net',
        '/${target.bucketName}/${_azurePath(objectPath)}',
      ),
      headers: {
        HttpHeaders.authorizationHeader: 'Bearer $token',
        'x-ms-date': HttpDate.format(DateTime.now().toUtc()),
        'x-ms-version': '2023-11-03',
      },
    );

    if (response.statusCode != 200) {
      throw Exception(
        'Azure Blob read failed: ${response.statusCode} ${response.body}',
      );
    }

    return response.body;
  }

  Future<String> _resolveAzureStorageToken(Map<String, dynamic> cfg) async {
    final tenantId = cfg['tenant_id']?.toString().trim() ?? '';
    final clientId = cfg['client_id']?.toString().trim() ?? '';
    final authType =
        cfg['auth_type']?.toString().trim() ?? 'workload_identity_federation';

    if (tenantId.isEmpty || clientId.isEmpty) {
      throw Exception(
        'Connected Azure integration is missing tenant_id or client_id.',
      );
    }

    if (authType == 'client_secret') {
      final encryptedSecret = cfg['encrypted_secret']?.toString().trim() ?? '';
      if (encryptedSecret.isEmpty) {
        throw Exception(
          'Connected Azure integration is missing client_secret credentials.',
        );
      }

      return _azureTokenService.acquireTokenWithSecret(
        tenantId: tenantId,
        clientId: clientId,
        clientSecret: _encryption.decrypt(encryptedSecret),
        scopes: const [AzureEntraTokenService.storageScope],
      );
    }

    return _azureTokenService.acquireTokenWithAssertion(
      tenantId: tenantId,
      clientId: clientId,
      scopes: const [AzureEntraTokenService.storageScope],
    );
  }

  String _generateFilePath(String projectId, String userId, String fileName) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final safeUserId = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeFileName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return 'projects/$projectId/users/$safeUserId/files/$timestamp-$safeFileName';
  }

  String _normalizeObjectPath(String filePath) {
    if (filePath.startsWith('gs://')) {
      final uri = Uri.parse(filePath);
      return uri.pathSegments.skip(1).join('/');
    }
    if (filePath.startsWith('s3://')) {
      final withoutScheme = filePath.substring('s3://'.length);
      final slashIndex = withoutScheme.indexOf('/');
      return slashIndex == -1 ? '' : withoutScheme.substring(slashIndex + 1);
    }
    final uri = Uri.tryParse(filePath);
    if (uri != null &&
        uri.host.contains('.blob.core.windows.net') &&
        uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.skip(1).join('/');
    }
    return filePath.startsWith('/') ? filePath.substring(1) : filePath;
  }

  bool _looksLikeStoragePath(String value) {
    final trimmed = value.trim();
    if (trimmed.startsWith('gs://') || trimmed.startsWith('s3://')) {
      return true;
    }

    final uri = Uri.tryParse(trimmed);
    return uri != null && uri.host.contains('.blob.core.windows.net');
  }

  _StoragePathDescriptor? _parseStorageDescriptor(String storagePath) {
    final trimmed = storagePath.trim();
    if (trimmed.startsWith('gs://')) {
      final withoutScheme = trimmed.substring('gs://'.length);
      final slashIndex = withoutScheme.indexOf('/');
      if (slashIndex <= 0 || slashIndex == withoutScheme.length - 1) {
        return null;
      }
      return _StoragePathDescriptor(
        provider: 'gcp',
        bucketName: withoutScheme.substring(0, slashIndex),
        objectPath: withoutScheme.substring(slashIndex + 1),
      );
    }

    if (trimmed.startsWith('s3://')) {
      final withoutScheme = trimmed.substring('s3://'.length);
      final slashIndex = withoutScheme.indexOf('/');
      if (slashIndex <= 0 || slashIndex == withoutScheme.length - 1) {
        return null;
      }
      return _StoragePathDescriptor(
        provider: 'aws',
        bucketName: withoutScheme.substring(0, slashIndex),
        objectPath: withoutScheme.substring(slashIndex + 1),
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.host.contains('.blob.core.windows.net') &&
        uri.pathSegments.length >= 2) {
      final storageAccountName = uri.host.split('.').first;
      return _StoragePathDescriptor(
        provider: 'azure',
        bucketName: uri.pathSegments.first,
        objectPath: uri.pathSegments.skip(1).join('/'),
        storageAccountName: storageAccountName,
      );
    }

    return null;
  }

  String _azurePath(String objectPath) {
    return objectPath.split('/').map(Uri.encodeComponent).join('/');
  }
}

class _ResolvedStorageTarget {
  final String provider;
  final String bucketName;
  final String? storageAccountName;
  final Map<String, dynamic> config;
  final Integration? integration;

  const _ResolvedStorageTarget({
    required this.provider,
    required this.bucketName,
    required this.config,
    required this.integration,
    this.storageAccountName,
  });

  factory _ResolvedStorageTarget.fromIntegration({
    required Integration integration,
    required String bucketName,
  }) {
    final config = integration.config ?? const <String, dynamic>{};
    return _ResolvedStorageTarget(
      provider: integration.provider.toLowerCase(),
      bucketName: bucketName,
      storageAccountName: config['storage_account_name']?.toString().trim(),
      config: config,
      integration: integration,
    );
  }
}

class _StoragePathDescriptor {
  final String provider;
  final String? bucketName;
  final String objectPath;
  final String? storageAccountName;

  const _StoragePathDescriptor({
    required this.provider,
    required this.bucketName,
    required this.objectPath,
    this.storageAccountName,
  });
}
