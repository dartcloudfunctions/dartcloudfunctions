import 'dart:convert';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';

void main() {
  group('FunctionController uploadCodeFile', () {
    test('returns 403 when Azure Blob upload permissions are missing', () async {
      final controller = FunctionController(
        _UnusedFunctionService(),
        _FailingFileUploadService(
          const StorageOperationException(
            statusCode: 403,
            code: 'AZURE_BLOB_PERMISSION_DENIED',
            provider: 'azure',
            operation: 'upload',
            message:
                'Azure Blob upload failed: insufficient Azure Blob data-plane '
                'permissions for storage account "dcfstorage12345" container '
                '"functions". Grant "Storage Blob Data Contributor" to the '
                'configured Azure identity. Azure code: AuthorizationPermissionMismatch.',
          ),
        ),
        _UnusedPostgresPool(),
        _UnusedNotificationService(),
      );

      final response = await controller.uploadCodeFile(
        _multipartRequest([
          const _MultipartField('projectId', 'proj_123'),
          const _MultipartField('provider', 'azure'),
          const _MultipartFile(
            name: 'file',
            filename: 'main.dart',
            content: 'void main() => print("hello");',
            contentType: 'text/plain',
          ),
        ]),
      );

      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      final error = payload['error'] as Map<String, dynamic>;

      expect(response.statusCode, 403);
      expect(error['code'], 'CODE_UPLOAD_FAILED');
      expect(error['storageErrorCode'], 'AZURE_BLOB_PERMISSION_DENIED');
      expect(
        error['message'],
        contains('Grant "Storage Blob Data Contributor"'),
      );
    });
  });
}

Request _multipartRequest(List<_MultipartPart> parts) {
  const boundary = 'test-boundary';
  final body = StringBuffer();

  for (final part in parts) {
    body.write('--$boundary\r\n');
    body.write('Content-Disposition: form-data; name="${part.name}"');

    if (part is _MultipartFile) {
      body.write('; filename="${part.filename}"\r\n');
      if (part.contentType != null) {
        body.write('Content-Type: ${part.contentType}\r\n');
      }
      body.write('\r\n${part.content}\r\n');
      continue;
    }

    body.write('\r\n\r\n${part.content}\r\n');
  }

  body.write('--$boundary--\r\n');

  return Request(
    'POST',
    Uri.parse('https://example.com/api/v1/functions/upload/code'),
    headers: {'content-type': 'multipart/form-data; boundary=$boundary'},
    context: {
      'user': {
        'uid': 'user_123',
        'tenant_id': 'tenant_123',
        'subscription': {'plan': 'enhanced', 'status': 'active'},
      },
    },
    body: Stream<List<int>>.value(utf8.encode(body.toString())),
  );
}

sealed class _MultipartPart {
  final String name;
  final String content;

  const _MultipartPart(this.name, this.content);
}

final class _MultipartField extends _MultipartPart {
  const _MultipartField(super.name, super.content);
}

final class _MultipartFile extends _MultipartPart {
  final String filename;
  final String? contentType;

  const _MultipartFile({
    required String name,
    required this.filename,
    required String content,
    this.contentType,
  }) : super(name, content);
}

final class _FailingFileUploadService implements FileUploadService {
  _FailingFileUploadService(this._error);

  final Object _error;

  @override
  Future<Map<String, dynamic>> uploadCodeFile({
    String? provider,
    String? bucketName,
    required String projectId,
    required String userId,
    required String fileName,
    required String content,
  }) async {
    throw _error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FileUploadService call: ${invocation.memberName}',
    );
  }
}

final class _UnusedFunctionService implements FunctionService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FunctionService call: ${invocation.memberName}',
    );
  }
}

final class _UnusedPostgresPool implements PostgresPool {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected PostgresPool call: ${invocation.memberName}',
    );
  }
}

final class _UnusedNotificationService implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected NotificationService call: ${invocation.memberName}',
    );
  }
}
