import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' show MediaType;
import 'package:mime/mime.dart';

final class FunctionUploadHttpException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const FunctionUploadHttpException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  @override
  String toString() => message;
}

final class FunctionUploadPayload {
  final String? provider;
  final String? bucketName;
  final String? projectId;
  final String fileName;
  final String content;

  const FunctionUploadPayload({
    required this.provider,
    required this.bucketName,
    required this.projectId,
    required this.fileName,
    required this.content,
  });
}

final class FunctionUploadHttpUtils {
  static Future<FunctionUploadPayload> parseMultipartTextFile(
    Request request, {
    required String defaultFileName,
    String fieldName = 'file',
  }) async {
    final rawContentType = request.headers[HttpHeaders.contentTypeHeader] ?? '';
    if (!rawContentType.toLowerCase().contains('multipart/form-data')) {
      throw const FunctionUploadHttpException(
        statusCode: 415,
        code: 'UNSUPPORTED_MEDIA_TYPE',
        message:
            'Content-Type must be multipart/form-data with a single "file" field.',
      );
    }

    final mediaType = MediaType.parse(rawContentType);
    final boundary = mediaType.parameters['boundary'];
    if (boundary == null || boundary.isEmpty) {
      throw const FunctionUploadHttpException(
        statusCode: 400,
        code: 'MISSING_MULTIPART_BOUNDARY',
        message: 'Missing multipart boundary.',
      );
    }

    final fields = <String, String>{};
    Uint8List? fileBytes;
    String? uploadedFileName;

    final parts = await request
        .read()
        .cast<List<int>>()
        .transform(MimeMultipartTransformer(boundary))
        .toList();

    for (final part in parts) {
      final contentDisposition = part.headers['content-disposition'] ?? '';
      final name = _extractDispositionValue(contentDisposition, 'name');
      if (name == null || name.isEmpty) {
        continue;
      }

      final filename = _extractDispositionValue(contentDisposition, 'filename');
      final chunks = await part.toList();
      final bytes = Uint8List.fromList(
        chunks.expand((chunk) => chunk).toList(),
      );

      if (filename != null && filename.isNotEmpty) {
        if (name != fieldName) {
          continue;
        }
        fileBytes = bytes;
        uploadedFileName = filename;
        continue;
      }

      fields[name] = utf8.decode(bytes);
    }

    if (fileBytes == null) {
      throw FunctionUploadHttpException(
        statusCode: 400,
        code: 'MISSING_FILE',
        message: 'Missing multipart file field "$fieldName".',
      );
    }

    return FunctionUploadPayload(
      provider: _firstNonEmpty(fields['provider']),
      bucketName: _firstNonEmpty(fields['bucketName'], fields['bucket_name']),
      projectId: _firstNonEmpty(fields['projectId'], fields['project_id']),
      fileName:
          _firstNonEmpty(
            fields['fileName'],
            fields['file_name'],
            uploadedFileName,
            defaultFileName,
          ) ??
          defaultFileName,
      content: _decodeTextFile(fileBytes),
    );
  }

  static String _decodeTextFile(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const FunctionUploadHttpException(
        statusCode: 400,
        code: 'INVALID_FILE_ENCODING',
        message: 'Uploaded file must be valid UTF-8 text.',
      );
    }
  }

  static String? _extractDispositionValue(
    String contentDisposition,
    String attribute,
  ) {
    return RegExp(
      '$attribute="([^"]+)"',
    ).firstMatch(contentDisposition)?.group(1);
  }

  static String? _firstNonEmpty(
    String? first, [
    String? second,
    String? third,
    String? fourth,
  ]) {
    for (final value in <String?>[first, second, third, fourth]) {
      if (value != null && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }
}
