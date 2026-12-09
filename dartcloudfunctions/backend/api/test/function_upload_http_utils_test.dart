import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/function/create_functions/function_upload_http_utils.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';

void main() {
  group('FunctionUploadHttpUtils.parseMultipartTextFile', () {
    test('parses multipart uploads with file and metadata fields', () async {
      final request = _multipartRequest([
        const _MultipartField('projectId', 'proj_123'),
        const _MultipartField('provider', 'gcp'),
        const _MultipartField('bucketName', 'dcf-bucket'),
        const _MultipartField('fileName', 'main.dart'),
        const _MultipartFile(
          name: 'file',
          filename: 'ignored.dart',
          content: 'void main() => print("hello");',
          contentType: 'text/plain',
        ),
      ]);

      final payload = await FunctionUploadHttpUtils.parseMultipartTextFile(
        request,
        defaultFileName: 'function.dart',
      );

      expect(payload.projectId, 'proj_123');
      expect(payload.provider, 'gcp');
      expect(payload.bucketName, 'dcf-bucket');
      expect(payload.fileName, 'main.dart');
      expect(payload.content, 'void main() => print("hello");');
    });

    test('rejects non-multipart requests with 415', () async {
      final request = Request(
        'POST',
        Uri.parse('https://example.com/api/v1/functions/upload/code'),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode({'projectId': 'proj_123'}),
      );

      await expectLater(
        FunctionUploadHttpUtils.parseMultipartTextFile(
          request,
          defaultFileName: 'function.dart',
        ),
        throwsA(
          isA<FunctionUploadHttpException>()
              .having((e) => e.statusCode, 'statusCode', 415)
              .having((e) => e.code, 'code', 'UNSUPPORTED_MEDIA_TYPE'),
        ),
      );
    });

    test('rejects multipart requests without the file field', () async {
      final request = _multipartRequest([
        const _MultipartField('project_id', 'proj_123'),
      ]);

      await expectLater(
        FunctionUploadHttpUtils.parseMultipartTextFile(
          request,
          defaultFileName: 'function.dart',
        ),
        throwsA(
          isA<FunctionUploadHttpException>()
              .having((e) => e.statusCode, 'statusCode', 400)
              .having((e) => e.code, 'code', 'MISSING_FILE'),
        ),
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
