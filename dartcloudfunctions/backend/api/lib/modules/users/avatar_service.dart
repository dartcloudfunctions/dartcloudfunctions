// api/lib/modules/users/avatar_service.dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:googleapis/storage/v1.dart' as storage_api;
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class AvatarService {
  final LOGGING.Logger _logger = LOGGING.Logger('AvatarService');

  final String bucketName;
  final Future<auth.AutoRefreshingAuthClient> Function() _authClientFactory;

  // Allowed content types and max size
  static const allowedTypes = [
    'image/jpeg',
    'image/png',
    'image/gif',
    'image/webp',
  ];
  static const maxSizeBytes = 5 * 1024 * 1024; // 5MB

  AvatarService({
    required this.bucketName,
    required Future<auth.AutoRefreshingAuthClient> Function() authClientFactory,
  }) : _authClientFactory = authClientFactory;

  /// Generate object path with content hash
  String _generateObjectPath(String tenantId, String userId, String extension) {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final hash = md5.convert(utf8.encode('$userId-$timestamp')).toString();
    return 'tenants/$tenantId/users/$userId/$hash.$extension';
  }

  /// Validate content type
  bool isValidContentType(String contentType) {
    return allowedTypes.contains(contentType);
  }

  /// Get file extension from content type
  String getExtensionFromContentType(String contentType) {
    switch (contentType) {
      case 'image/jpeg':
        return 'jpg';
      case 'image/png':
        return 'png';
      case 'image/gif':
        return 'gif';
      case 'image/webp':
        return 'webp';
      default:
        return 'jpg';
    }
  }

  /// Upload system admin avatar (No tenantId required)
  Future<Map<String, dynamic>> uploadAdminAvatar({
    required String userId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (!isValidContentType(contentType)) {
      throw ArgumentError(
        'Invalid content type: $contentType. Allowed: ${allowedTypes.join(", ")}',
      );
    }

    // Validate size
    if (bytes.length > maxSizeBytes) {
      throw ArgumentError(
        'File too large: ${bytes.length} bytes. Max: $maxSizeBytes bytes (5MB)',
      );
    }

    final extension = getExtensionFromContentType(contentType);
    final objectPath = _generateObjectPath('admin-user', userId, extension);

    final client = await _authClientFactory();
    try {
      final storage = storage_api.StorageApi(client);

      // Create object metadata
      final object = storage_api.Object()
        ..name = objectPath
        ..contentType = contentType;

      // Upload bytes as stream
      final media = storage_api.Media(
        Stream.value(bytes),
        bytes.length,
        contentType: contentType,
      );

      await storage.objects.insert(object, bucketName, uploadMedia: media);

      _logger.info('Uploaded avatar: $objectPath (${bytes.length} bytes)');

      return {
        'objectPath': objectPath,
        'contentType': contentType,
        'size': bytes.length,
        'uploadedAt': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      _logger.severe('Error uploading avatar: $e');
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Upload avatar bytes directly to GCS (proxy upload)
  Future<Map<String, dynamic>> uploadAvatar({
    required String tenantId,
    required String userId,
    required Uint8List bytes,
    required String contentType,
  }) async {
    // Validate content type
    if (!isValidContentType(contentType)) {
      throw ArgumentError(
        'Invalid content type: $contentType. Allowed: ${allowedTypes.join(", ")}',
      );
    }

    // Validate size
    if (bytes.length > maxSizeBytes) {
      throw ArgumentError(
        'File too large: ${bytes.length} bytes. Max: $maxSizeBytes bytes (5MB)',
      );
    }

    final extension = getExtensionFromContentType(contentType);
    final objectPath = _generateObjectPath(tenantId, userId, extension);

    final client = await _authClientFactory();
    try {
      final storage = storage_api.StorageApi(client);

      // Create object metadata
      final object = storage_api.Object()
        ..name = objectPath
        ..contentType = contentType;

      // Upload bytes as stream
      final media = storage_api.Media(
        Stream.value(bytes),
        bytes.length,
        contentType: contentType,
      );

      await storage.objects.insert(object, bucketName, uploadMedia: media);

      _logger.info('Uploaded avatar: $objectPath (${bytes.length} bytes)');

      return {
        'objectPath': objectPath,
        'contentType': contentType,
        'size': bytes.length,
        'uploadedAt': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      _logger.severe('Error uploading avatar: $e');
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Get avatar bytes from GCS (proxy serve)
  Future<Map<String, dynamic>> getAvatarBytes(String objectPath) async {
    final client = await _authClientFactory();
    try {
      final storage = storage_api.StorageApi(client);

      // Get object metadata first
      final metadata =
          await storage.objects.get(bucketName, objectPath)
              as storage_api.Object;

      // Download object bytes
      final media =
          await storage.objects.get(
                bucketName,
                objectPath,
                downloadOptions: storage_api.DownloadOptions.fullMedia,
              )
              as storage_api.Media;

      final List<int> bytes = [];
      await for (final chunk in media.stream) {
        bytes.addAll(chunk);
      }

      return {
        'bytes': Uint8List.fromList(bytes),
        'contentType': metadata.contentType ?? 'image/jpeg',
        'size': bytes.length,
      };
    } catch (e) {
      _logger.severe('Error getting avatar: $e');
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Delete avatar object from storage
  Future<void> deleteObject(String objectPath) async {
    final client = await _authClientFactory();
    try {
      final storage = storage_api.StorageApi(client);
      await storage.objects.delete(bucketName, objectPath);
      _logger.info('Deleted avatar: $objectPath');
    } catch (e) {
      _logger.severe('Error deleting object: $e');
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Check if object exists
  Future<bool> objectExists(String objectPath) async {
    final client = await _authClientFactory();
    try {
      final storage = storage_api.StorageApi(client);
      await storage.objects.get(bucketName, objectPath);
      return true;
    } on storage_api.DetailedApiRequestError catch (e) {
      if (e.status == 404) return false;
      rethrow;
    } catch (e) {
      return false;
    } finally {
      client.close();
    }
  }
}
