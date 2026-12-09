import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/auth/password_reset_email_sender.dart';
import 'package:test/test.dart';

void main() {
  group('IdentityToolkitPasswordResetEmailSender', () {
    test(
      'posts a Firebase password reset request with the web API key',
      () async {
        Uri? capturedUri;
        Map<String, String>? capturedHeaders;
        String? capturedBody;

        final sender = IdentityToolkitPasswordResetEmailSender(
          apiKey: 'test-web-api-key',
          httpReferer: 'https://admin.example.com/settings',
          httpPost: (uri, {required headers, required body}) async {
            capturedUri = uri;
            capturedHeaders = headers;
            capturedBody = body;
            return const PasswordResetHttpResponse(statusCode: 200, body: '{}');
          },
        );

        await sender.sendPasswordResetEmail(' user@example.com ');

        expect(capturedUri?.host, 'identitytoolkit.googleapis.com');
        expect(capturedUri?.path, '/v1/accounts:sendOobCode');
        expect(capturedUri?.queryParameters['key'], 'test-web-api-key');
        expect(capturedHeaders?['Content-Type'], contains('application/json'));
        expect(capturedHeaders?['Referer'], 'https://admin.example.com/settings/');

        final payload = jsonDecode(capturedBody!) as Map<String, dynamic>;
        expect(payload['requestType'], 'PASSWORD_RESET');
        expect(payload['email'], 'user@example.com');
      },
    );

    test('fails before network when the Firebase web API key is missing', () {
      final sender = IdentityToolkitPasswordResetEmailSender(
        apiKey: ' ',
        httpPost: (_, {required headers, required body}) async {
          fail('HTTP should not be called without a web API key');
        },
      );

      expect(
        () => sender.sendPasswordResetEmail('user@example.com'),
        throwsA(
          isA<PasswordResetEmailException>()
              .having(
                (error) => error.statusCode,
                'statusCode',
                HttpStatus.internalServerError,
              )
              .having(
                (error) => error.code,
                'code',
                'firebase-web-api-key-missing',
              ),
        ),
      );
    });

    test('maps invalid email responses to a 400 client error', () {
      final sender = IdentityToolkitPasswordResetEmailSender(
        apiKey: 'test-web-api-key',
        httpPost: (_, {required headers, required body}) async {
          return const PasswordResetHttpResponse(
            statusCode: 400,
            body: '{"error":{"message":"INVALID_EMAIL"}}',
          );
        },
      );

      expect(
        () => sender.sendPasswordResetEmail('not-an-email'),
        throwsA(
          isA<PasswordResetEmailException>()
              .having(
                (error) => error.statusCode,
                'statusCode',
                HttpStatus.badRequest,
              )
              .having((error) => error.code, 'code', 'invalid-email'),
        ),
      );
    });

    test('maps Firebase configuration responses to a 502 dependency error', () {
      final sender = IdentityToolkitPasswordResetEmailSender(
        apiKey: 'test-web-api-key',
        httpPost: (_, {required headers, required body}) async {
          return const PasswordResetHttpResponse(
            statusCode: 400,
            body: '{"error":{"message":"CONFIGURATION_NOT_FOUND"}}',
          );
        },
      );

      expect(
        () => sender.sendPasswordResetEmail('user@example.com'),
        throwsA(
          isA<PasswordResetEmailException>()
              .having(
                (error) => error.statusCode,
                'statusCode',
                HttpStatus.badGateway,
              )
              .having(
                (error) => error.code,
                'code',
                'firebase-email-service-misconfigured',
              ),
        ),
      );
    });

    test('maps API key referrer restriction responses to a 502 dependency error', () {
      final sender = IdentityToolkitPasswordResetEmailSender(
        apiKey: 'test-web-api-key',
        httpPost: (_, {required headers, required body}) async {
          return const PasswordResetHttpResponse(
            statusCode: 403,
            body:
                '{"error":{"details":[{"reason":"API_KEY_HTTP_REFERRER_BLOCKED"}]}}',
          );
        },
      );

      expect(
        () => sender.sendPasswordResetEmail('user@example.com'),
        throwsA(
          isA<PasswordResetEmailException>()
              .having(
                (error) => error.statusCode,
                'statusCode',
                HttpStatus.badGateway,
              )
              .having(
                (error) => error.code,
                'code',
                'firebase-email-service-misconfigured',
              ),
        ),
      );
    });
  });
}
