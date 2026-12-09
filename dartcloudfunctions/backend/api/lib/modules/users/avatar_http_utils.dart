import 'dart:io';
import 'dart:typed_data';

import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' show MediaType;
import 'package:mime/mime.dart';

class AvatarUploadPayload {
  final Uint8List bytes;
  final String contentType;
  final String filename;

  const AvatarUploadPayload({
    required this.bytes,
    required this.contentType,
    required this.filename,
  });
}

class AvatarHttpUtils {
  static Future<AvatarUploadPayload> parseMultipartAvatarUpload(
    Request request, {
    String fieldName = 'avatar',
  }) async {
    final rawContentType = request.headers[HttpHeaders.contentTypeHeader] ?? '';
    if (!rawContentType.toLowerCase().contains('multipart/form-data')) {
      throw ArgumentError('Avatar upload must use multipart/form-data.');
    }

    final mediaType = MediaType.parse(rawContentType);
    final boundary = mediaType.parameters['boundary'];
    if (boundary == null || boundary.isEmpty) {
      throw ArgumentError('Missing multipart boundary.');
    }

    final parts = await request
        .read()
        .cast<List<int>>()
        .transform(MimeMultipartTransformer(boundary))
        .toList();

    for (final part in parts) {
      final contentDisposition = part.headers['content-disposition'] ?? '';
      final name = RegExp(r'name="([^"]+)"')
          .firstMatch(contentDisposition)
          ?.group(1);
      if (name != fieldName) {
        continue;
      }

      final filename = RegExp(r'filename="([^"]+)"')
              .firstMatch(contentDisposition)
              ?.group(1) ??
          'avatar';

      final chunks = await part.toList();
      final bytes = Uint8List.fromList(chunks.expand((chunk) => chunk).toList());
      final detectedContentType =
          part.headers[HttpHeaders.contentTypeHeader] ??
          lookupMimeType(filename) ??
          'application/octet-stream';

      return AvatarUploadPayload(
        bytes: bytes,
        contentType: detectedContentType,
        filename: filename,
      );
    }

    throw ArgumentError('Missing avatar file field "avatar".');
  }

  static String? buildAbsoluteUrl(
    Request request,
    String path, {
    String? cacheVersion,
  }) {
    if (path.isEmpty) {
      return null;
    }

    final forwardedProto = (request.headers['x-forwarded-proto'] ?? '')
        .split(',')
        .first
        .trim();
    final forwardedHost = (request.headers['x-forwarded-host'] ?? '')
        .split(',')
        .first
        .trim();

    final scheme = forwardedProto.isNotEmpty
        ? forwardedProto
        : request.requestedUri.scheme;
    final authority = forwardedHost.isNotEmpty
        ? forwardedHost
        : request.requestedUri.authority;

    if (scheme.isEmpty || authority.isEmpty) {
      return null;
    }

    final uri = Uri.parse('$scheme://$authority').replace(
      path: path,
      queryParameters: cacheVersion == null ? null : {'v': cacheVersion},
    );
    return uri.toString();
  }
}
