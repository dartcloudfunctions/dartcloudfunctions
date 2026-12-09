import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

final class AwsTemporaryCredentials {
  final String accessKeyId;
  final String secretAccessKey;
  final String sessionToken;
  final DateTime? expiration;

  const AwsTemporaryCredentials({
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.sessionToken,
    this.expiration,
  });
}

typedef AwsOidcTokenLoader = Future<String> Function(String path);

final class AwsOidcCredentialProvider {
  static const String defaultTokenPath =
      '/var/run/secrets/kubernetes.io/serviceaccount/token';

  final http.Client _httpClient;
  final AwsOidcTokenLoader _tokenLoader;

  AwsOidcCredentialProvider({
    http.Client? httpClient,
    AwsOidcTokenLoader? tokenLoader,
  }) : _httpClient = httpClient ?? http.Client(),
       _tokenLoader =
           tokenLoader ?? ((path) async => File(path).readAsString());

  Future<AwsTemporaryCredentials> assumeRoleWithWebIdentity({
    required Map<String, dynamic> config,
    String roleSessionName = 'dcf-storage',
    int durationSeconds = 3600,
  }) async {
    final roleArn = resolveRoleArn(config);
    final region = resolveRegion(config);
    final tokenPath = resolveWebIdentityTokenPath(config);

    if (roleArn == null) {
      throw StateError(
        'Connected AWS integration must use OIDC and include role_arn.',
      );
    }
    if (region == null) {
      throw StateError('Connected AWS integration must include an AWS region.');
    }

    final token = (await _tokenLoader(tokenPath)).trim();
    if (token.isEmpty) {
      throw StateError('AWS web identity token file is empty: $tokenPath');
    }

    final form = <String, String>{
      'Action': 'AssumeRoleWithWebIdentity',
      'Version': '2011-06-15',
      'RoleArn': roleArn,
      'RoleSessionName': _sanitizeRoleSessionName(roleSessionName),
      'WebIdentityToken': token,
      'DurationSeconds': durationSeconds.toString(),
    };
    final body = form.entries
        .map(
          (entry) =>
              '${Uri.encodeQueryComponent(entry.key)}='
              '${Uri.encodeQueryComponent(entry.value)}',
        )
        .join('&');

    final response = await _httpClient
        .post(
          Uri.parse('https://sts.$region.amazonaws.com/'),
          headers: const {
            HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode != 200) {
      final code = _xmlValue(response.body, 'Code');
      final message = _xmlValue(response.body, 'Message');
      final suffix = message == null || message.isEmpty
          ? response.body
          : '${code ?? 'AWS_STS_ERROR'}: $message';
      throw Exception(
        'AWS OIDC AssumeRoleWithWebIdentity failed: '
        '${response.statusCode} $suffix',
      );
    }

    final accessKeyId = _requiredXml(response.body, 'AccessKeyId');
    final secretAccessKey = _requiredXml(response.body, 'SecretAccessKey');
    final sessionToken = _requiredXml(response.body, 'SessionToken');
    final expiration = _xmlValue(response.body, 'Expiration');

    return AwsTemporaryCredentials(
      accessKeyId: accessKeyId,
      secretAccessKey: secretAccessKey,
      sessionToken: sessionToken,
      expiration: expiration == null ? null : DateTime.tryParse(expiration),
    );
  }

  static String? resolveRoleArn(Map<String, dynamic> config) => _firstNonEmpty(
    config,
    const ['role_arn', 'roleArn', 'awsRoleArn', 'aws_role_arn', 'AWS_ROLE_ARN'],
  );

  static String? resolveRegion(Map<String, dynamic> config) => _firstNonEmpty(
    config,
    const ['region', 'aws_region', 'awsRegion', 'AWS_REGION'],
  );

  static String resolveWebIdentityTokenPath(Map<String, dynamic> config) =>
      _firstNonEmpty(config, const [
        'oidc_token_path',
        'oidcTokenPath',
        'web_identity_token_file',
        'webIdentityTokenFile',
        'aws_web_identity_token_file',
        'awsWebIdentityTokenFile',
        'AWS_WEB_IDENTITY_TOKEN_FILE',
      ]) ??
      Platform.environment['AWS_WEB_IDENTITY_TOKEN_FILE']?.trim() ??
      Platform.environment['AWS_OIDC_TOKEN_FILE']?.trim() ??
      defaultTokenPath;

  static Map<String, String> buildAwsSigV4Headers({
    required String method,
    required String host,
    required String canonicalUri,
    required String region,
    required String service,
    required String payloadHash,
    required AwsTemporaryCredentials credentials,
    String canonicalQuery = '',
    String? contentType,
    DateTime? now,
  }) {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final amzDate = _amzDate(timestamp);
    final dateStamp = _dateStamp(timestamp);
    final canonicalHeaderValues = <String, String>{
      'host': host,
      'x-amz-content-sha256': payloadHash,
      'x-amz-date': amzDate,
      'x-amz-security-token': credentials.sessionToken,
    };

    final normalizedContentType = contentType?.trim();
    if (normalizedContentType != null && normalizedContentType.isNotEmpty) {
      canonicalHeaderValues['content-type'] = normalizedContentType;
    }

    final sortedHeaderNames = canonicalHeaderValues.keys.toList()..sort();
    final canonicalHeaders = sortedHeaderNames
        .map(
          (name) =>
              '$name:${_normalizeHeaderValue(canonicalHeaderValues[name]!)}\n',
        )
        .join();
    final signedHeaders = sortedHeaderNames.join(';');
    final canonicalRequest =
        '${method.toUpperCase()}\n'
        '$canonicalUri\n'
        '$canonicalQuery\n'
        '$canonicalHeaders\n'
        '$signedHeaders\n'
        '$payloadHash';
    final credentialScope = '$dateStamp/$region/$service/aws4_request';
    final stringToSign =
        'AWS4-HMAC-SHA256\n'
        '$amzDate\n'
        '$credentialScope\n'
        '${sha256.convert(utf8.encode(canonicalRequest))}';
    final signature = _awsSignature(
      credentials.secretAccessKey,
      dateStamp,
      region,
      service,
      stringToSign,
    );

    return {
      for (final entry in canonicalHeaderValues.entries) entry.key: entry.value,
      HttpHeaders.authorizationHeader:
          'AWS4-HMAC-SHA256 '
          'Credential=${credentials.accessKeyId}/$credentialScope, '
          'SignedHeaders=$signedHeaders, Signature=$signature',
    };
  }

  static String canonicalUri(String objectPath) {
    if (objectPath.isEmpty || objectPath == '/') return '/';
    final normalized = objectPath.startsWith('/')
        ? objectPath.substring(1)
        : objectPath;
    return '/${normalized.split('/').map(Uri.encodeComponent).join('/')}';
  }

  static String? _firstNonEmpty(
    Map<String, dynamic> config,
    List<String> keys,
  ) {
    for (final key in keys) {
      final value = config[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  static String _sanitizeRoleSessionName(String value) {
    final sanitized = value.trim().replaceAll(
      RegExp(r'[^A-Za-z0-9+=,.@-]'),
      '-',
    );
    if (sanitized.isEmpty) return 'dcf-storage';
    return sanitized.length <= 64 ? sanitized : sanitized.substring(0, 64);
  }

  static String _normalizeHeaderValue(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String _requiredXml(String xml, String tagName) {
    final value = _xmlValue(xml, tagName);
    if (value == null || value.isEmpty) {
      throw Exception('AWS STS response did not include $tagName.');
    }
    return value;
  }

  static String? _xmlValue(String xml, String tagName) {
    final match = RegExp(
      '<$tagName>([^<]+)</$tagName>',
      caseSensitive: false,
    ).firstMatch(xml);
    return match?.group(1)?.trim();
  }

  static String _dateStamp(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';

  static String _amzDate(DateTime d) =>
      '${_dateStamp(d)}T'
      '${d.hour.toString().padLeft(2, '0')}'
      '${d.minute.toString().padLeft(2, '0')}'
      '${d.second.toString().padLeft(2, '0')}Z';

  static String _awsSignature(
    String key,
    String dateStamp,
    String region,
    String service,
    String stringToSign,
  ) {
    final kDate = _hmac(utf8.encode('AWS4$key'), utf8.encode(dateStamp));
    final kRegion = _hmac(kDate, utf8.encode(region));
    final kService = _hmac(kRegion, utf8.encode(service));
    final kSigning = _hmac(kService, utf8.encode('aws4_request'));
    return _hmac(
      kSigning,
      utf8.encode(stringToSign),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static List<int> _hmac(List<int> key, List<int> data) =>
      Hmac(sha256, key).convert(data).bytes;
}
