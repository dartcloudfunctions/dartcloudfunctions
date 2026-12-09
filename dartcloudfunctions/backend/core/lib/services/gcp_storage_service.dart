import 'dart:convert';

import 'package:googleapis/storage/v1.dart';
import 'package:googleapis_auth/auth_io.dart';
import 'package:mime/mime.dart';

class GCPStorageService {
  late StorageApi _storageApi;

  GCPStorageService() {
    _initializeStorage();
  }

  Future<void> _initializeStorage() async {
    try {
      // Use application default credentials (works on GCP)
      final client = await clientViaApplicationDefaultCredentials(
        scopes: [StorageApi.devstorageReadWriteScope],
      );
      _storageApi = StorageApi(client);
    } catch (e) {
      print('❌ GCP Storage initialization failed: $e');
      // Fallback for local development
      final client = await clientViaApplicationDefaultCredentials(
        scopes: [StorageApi.devstorageReadWriteScope],
      );
      _storageApi = StorageApi(client);
    }
  }

  /// Upload a file to GCP Storage bucket
  Future<String> uploadFile({
    required String bucketName,
    required String fileName,
    required String content,
    required String projectId,
    required String userId,
    String? objectPath,
  }) async {
    try {
      // Determine content type based on file extension
      final mimeType = lookupMimeType(fileName) ?? 'application/octet-stream';

      // Create the object to upload
      final object = Object()
        ..name = objectPath ?? _generateFilePath(projectId, userId, fileName)
        ..contentType = mimeType;

      // Convert content to bytes
      final contentBytes = utf8.encode(content);

      // Upload to GCP Storage
      final response = await _storageApi.objects.insert(
        object,
        bucketName,
        uploadMedia: Media(
          Stream.value(contentBytes),
          contentBytes.length,
          contentType: mimeType,
        ),
      );

      print(
        '✅ File uploaded to GCP Storage: gs://$bucketName/${response.name}',
      );
      return 'gs://$bucketName/${response.name}';
    } catch (e, st) {
      print('❌ GCP Storage upload failed: $e\n$st');
      throw Exception('Failed to upload file to GCP Storage: $e');
    }
  }

  /// Generate a structured file path in the bucket
  String _generateFilePath(String projectId, String userId, String fileName) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final safeUserId = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeFileName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return 'projects/$projectId/users/$safeUserId/files/$timestamp-$safeFileName';
  }

  /// Get file content from GCP Storage
  Future<String> getFile({
    required String bucketName,
    required String filePath,
  }) async {
    try {
      final response =
          await _storageApi.objects.get(
                bucketName,
                filePath,
                downloadOptions: DownloadOptions.fullMedia,
              )
              as Media;

      // Collect bytes from the stream and convert to string
      final bytes = await response.stream.toList();
      final contentBytes = bytes.expand((chunk) => chunk).toList();
      final content = utf8.decode(contentBytes);

      return content;
    } catch (e) {
      throw Exception('Failed to get file from GCP Storage: $e');
    }
  }

  /// Delete file from GCP Storage
  Future<void> deleteFile({
    required String bucketName,
    required String filePath,
  }) async {
    try {
      await _storageApi.objects.delete(bucketName, filePath);
    } catch (e) {
      throw Exception('Failed to delete file from GCP Storage: $e');
    }
  }

  /// List files in a project folder
  Future<List<String>> listProjectFiles({
    required String bucketName,
    required String projectId,
  }) async {
    try {
      final response = await _storageApi.objects.list(
        bucketName,
        prefix: 'projects/$projectId/',
      );

      return response.items?.map((item) => item.name!).toList() ?? [];
    } catch (e) {
      throw Exception('Failed to list files from GCP Storage: $e');
    }
  }
}
