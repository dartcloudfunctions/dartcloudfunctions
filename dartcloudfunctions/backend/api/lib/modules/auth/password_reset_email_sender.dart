import 'dart:convert';
import 'dart:io';

typedef PasswordResetHttpPost =
    Future<PasswordResetHttpResponse> Function(
      Uri uri, {
      required Map<String, String> headers,
      required String body,
    });

class PasswordResetHttpResponse {
  final int statusCode;
  final String body;

  const PasswordResetHttpResponse({
    required this.statusCode,
    required this.body,
  });
}

class PasswordResetEmailException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const PasswordResetEmailException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  @override
  String toString() => message;
}

class IdentityToolkitPasswordResetEmailSender {
  final String apiKey;
  final String httpReferer;
  final PasswordResetHttpPost? httpPost;

  const IdentityToolkitPasswordResetEmailSender({
    required this.apiKey,
    this.httpReferer = '',
    this.httpPost,
  });

  Future<void> sendPasswordResetEmail(String email) async {
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty) {
      throw const PasswordResetEmailException(
        statusCode: HttpStatus.badRequest,
        code: 'email-required',
        message: 'Email is required.',
      );
    }

    final normalizedApiKey = apiKey.trim();
    if (normalizedApiKey.isEmpty) {
      throw const PasswordResetEmailException(
        statusCode: HttpStatus.internalServerError,
        code: 'firebase-web-api-key-missing',
        message: 'Password reset email service is not configured.',
      );
    }

    final response = await (httpPost ?? _postWithHttpClient)(
      Uri.https('identitytoolkit.googleapis.com', '/v1/accounts:sendOobCode', {
        'key': normalizedApiKey,
      }),
      headers: _headers,
      body: jsonEncode({
        'requestType': 'PASSWORD_RESET',
        'email': normalizedEmail,
      }),
    );

    if (response.statusCode < 200 || response.statusCode > 299) {
      throw _exceptionFromIdentityToolkitResponse(response);
    }
  }

  static Future<PasswordResetHttpResponse> _postWithHttpClient(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.postUrl(uri);
      headers.forEach(request.headers.set);
      request.write(body);

      final response = await request.close();
      final responseBody = await response.transform(utf8.decoder).join();
      return PasswordResetHttpResponse(
        statusCode: response.statusCode,
        body: responseBody,
      );
    } finally {
      client.close(force: true);
    }
  }

  Map<String, String> get _headers {
    final headers = {'Content-Type': 'application/json; charset=UTF-8'};
    final normalizedReferer = _normalizedReferer(httpReferer);
    if (normalizedReferer.isNotEmpty) {
      headers['Referer'] = normalizedReferer;
    }
    return headers;
  }

  static String _normalizedReferer(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return '';
    }

    final withoutTrailingSlash = trimmed.replaceFirst(RegExp(r'/+$'), '');
    return '$withoutTrailingSlash/';
  }

  static PasswordResetEmailException _exceptionFromIdentityToolkitResponse(
    PasswordResetHttpResponse response,
  ) {
    final firebaseMessage = _readFirebaseErrorMessage(response.body);

    switch (firebaseMessage) {
      case 'INVALID_EMAIL':
        return const PasswordResetEmailException(
          statusCode: HttpStatus.badRequest,
          code: 'invalid-email',
          message: 'Enter a valid account email address.',
        );
      case 'EMAIL_NOT_FOUND':
        return const PasswordResetEmailException(
          statusCode: HttpStatus.notFound,
          code: 'email-not-found',
          message: 'No Firebase account exists for that email address.',
        );
      case 'OPERATION_NOT_ALLOWED':
        return const PasswordResetEmailException(
          statusCode: HttpStatus.badRequest,
          code: 'password-provider-disabled',
          message: 'Password sign-in is not enabled for this Firebase project.',
        );
      case 'API_KEY_INVALID':
      case 'CONFIGURATION_NOT_FOUND':
      case 'PROJECT_NOT_FOUND':
      case 'API_KEY_HTTP_REFERRER_BLOCKED':
        return const PasswordResetEmailException(
          statusCode: HttpStatus.badGateway,
          code: 'firebase-email-service-misconfigured',
          message: 'Password reset email service is not configured.',
        );
    }

    final statusCode = response.statusCode >= 500
        ? HttpStatus.badGateway
        : HttpStatus.badRequest;
    return PasswordResetEmailException(
      statusCode: statusCode,
      code: 'password-reset-email-failed',
      message: 'Unable to send password setup email.',
    );
  }

  static String? _readFirebaseErrorMessage(String body) {
    try {
      final payload = jsonDecode(body);
      if (payload is! Map) {
        return null;
      }

      final error = payload['error'];
      if (error is Map) {
        final message = error['message']?.toString();
        if (message != null && message.isNotEmpty) {
          return message;
        }

        final details = error['details'];
        if (details is List) {
          for (final detail in details) {
            if (detail is Map && detail['reason'] is String) {
              return detail['reason'] as String;
            }
          }
        }
      }
    } catch (_) {
      return null;
    }

    return null;
  }
}
