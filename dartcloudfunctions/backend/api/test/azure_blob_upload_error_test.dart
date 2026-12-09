import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:test/test.dart';
import 'dart:convert';

void main() {
  group('buildAzureBlobStorageException', () {
    test(
      'maps AuthorizationPermissionMismatch to a clear RBAC remediation message',
      () {
        final error = buildAzureBlobStorageException(
          operation: 'upload',
          storageAccountName: 'dcfstorage12345',
          containerName: 'functions',
          response: http.Response.bytes(
            utf8.encode(
              '403 \uFEFF`AuthorizationPermissionMismatch` '
              'This request is not authorized to perform this operation using this permission.',
            ),
            403,
          ),
        );

        expect(error, isA<StorageOperationException>());
        expect(error.statusCode, 403);
        expect(error.code, 'AZURE_BLOB_PERMISSION_DENIED');
        expect(error.provider, 'azure');
        expect(error.operation, 'upload');
        expect(error.message, contains('Storage Blob Data Contributor'));
        expect(error.message, contains('AuthorizationPermissionMismatch'));
      },
    );
  });
}
