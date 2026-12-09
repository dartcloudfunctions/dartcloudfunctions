import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_wif_remediation.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

typedef GcpProjectedTokenLoader = Future<String> Function();

final class GcpImpersonationAccessToken {
  final String accessToken;
  final String audience;
  final bool usedDelegates;
  final String? runtimeServiceAccountEmail;

  const GcpImpersonationAccessToken({
    required this.accessToken,
    required this.audience,
    required this.usedDelegates,
    this.runtimeServiceAccountEmail,
  });
}

final class GcpDiagnosticStep {
  final String code;
  final String status;
  final String message;
  final Map<String, dynamic>? details;

  const GcpDiagnosticStep({
    required this.code,
    required this.status,
    required this.message,
    this.details,
  });

  Map<String, dynamic> toJson() => {
    'code': code,
    'status': status,
    'message': message,
    if (details != null && details!.isNotEmpty) 'details': details,
  };
}

final class GcpDiagnosticError {
  final String code;
  final String message;
  final int? statusCode;
  final Map<String, dynamic>? guidance;
  final String? rawBody;

  const GcpDiagnosticError({
    required this.code,
    required this.message,
    this.statusCode,
    this.guidance,
    this.rawBody,
  });

  Map<String, dynamic> toJson() => {
    'code': code,
    'message': message,
    if (statusCode != null) 'statusCode': statusCode,
    if (guidance != null && guidance!.isNotEmpty) 'guidance': guidance,
    if (rawBody != null && rawBody!.isNotEmpty) 'rawBody': rawBody,
  };
}

final class GcpImpersonationDiagnosticResult {
  final bool success;
  final String gcpProjectId;
  final String serviceAccountEmail;
  final String audience;
  final List<GcpDiagnosticStep> steps;
  final GcpDiagnosticError? error;

  const GcpImpersonationDiagnosticResult({
    required this.success,
    required this.gcpProjectId,
    required this.serviceAccountEmail,
    required this.audience,
    required this.steps,
    this.error,
  });

  Map<String, dynamic> toJson() => {
    'success': success,
    'gcpProjectId': gcpProjectId,
    'serviceAccountEmail': serviceAccountEmail,
    'audience': audience,
    'steps': steps.map((step) => step.toJson()).toList(),
    if (error != null) 'error': error!.toJson(),
  };
}

final class GcpImpersonationService {
  static const String projectedTokenPath =
      '/var/run/secrets/kubernetes.io/serviceaccount/token';
  static const String _defaultGkeServiceAccountSubject =
      'system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod';

  final http.Client httpClient;
  final GcpProjectedTokenLoader _projectedTokenLoader;

  GcpImpersonationService({
    http.Client? httpClient,
    GcpProjectedTokenLoader? projectedTokenLoader,
  }) : httpClient = httpClient ?? http.Client(),
       _projectedTokenLoader =
           projectedTokenLoader ?? _defaultProjectedTokenLoader;

  Future<GcpImpersonationAccessToken>
  exchangeProjectedKubernetesTokenForAccessToken({
    required String serviceAccountEmail,
    required Map<String, dynamic> workloadIdentitySource,
  }) async {
    final projectedToken = await _projectedTokenLoader();
    final workloadIdentity = resolveGcpWorkloadIdentitySettings(
      source: workloadIdentitySource,
    );
    final audience = workloadIdentity.audience;
    final federatedToken = await _exchangeProjectedTokenForFederatedToken(
      projectedToken: projectedToken,
      audience: audience,
    );

    final token = await _generateImpersonatedAccessToken(
      federatedToken: federatedToken,
      serviceAccountEmail: serviceAccountEmail,
      workloadIdentity: workloadIdentity,
    );

    return GcpImpersonationAccessToken(
      accessToken: token.accessToken,
      audience: audience,
      usedDelegates: token.usedDelegates,
      runtimeServiceAccountEmail: token.runtimeServiceAccountEmail,
    );
  }

  Future<GcpImpersonationDiagnosticResult> runDiagnostic({
    required String gcpProjectId,
    required String serviceAccountEmail,
    required Map<String, dynamic> workloadIdentitySource,
    String? bucketName,
    bool includeBucketList = false,
  }) async {
    final steps = <GcpDiagnosticStep>[];
    final audience = buildGcpStsAudience(source: workloadIdentitySource);

    late final String projectedToken;
    try {
      projectedToken = await _projectedTokenLoader();
      steps.add(
        GcpDiagnosticStep(
          code: 'PROJECTED_TOKEN_LOADED',
          status: 'success',
          message: 'Loaded the Kubernetes service account token.',
          details: {'tokenPath': projectedTokenPath},
        ),
      );
    } catch (error) {
      return _failedResult(
        gcpProjectId: gcpProjectId,
        serviceAccountEmail: serviceAccountEmail,
        audience: audience,
        steps: steps
          ..add(
            GcpDiagnosticStep(
              code: 'PROJECTED_TOKEN_LOADED',
              status: 'failed',
              message: error.toString(),
              details: {'tokenPath': projectedTokenPath},
            ),
          ),
        error: GcpDiagnosticError(
          code: 'PROJECTED_TOKEN_UNAVAILABLE',
          message: error.toString(),
        ),
      );
    }

    late final String federatedToken;
    try {
      federatedToken = await _exchangeProjectedTokenForFederatedToken(
        projectedToken: projectedToken,
        audience: audience,
      );
      steps.add(
        GcpDiagnosticStep(
          code: 'STS_TOKEN_EXCHANGED',
          status: 'success',
          message: 'Exchanged the projected token with Google STS.',
          details: {'audience': audience},
        ),
      );
    } catch (error) {
      return _failedResult(
        gcpProjectId: gcpProjectId,
        serviceAccountEmail: serviceAccountEmail,
        audience: audience,
        steps: steps
          ..add(
            GcpDiagnosticStep(
              code: 'STS_TOKEN_EXCHANGED',
              status: 'failed',
              message: error.toString(),
              details: {'audience': audience},
            ),
          ),
        error: GcpDiagnosticError(
          code: 'STS_TOKEN_EXCHANGE_FAILED',
          message: error.toString(),
        ),
      );
    }

    late final GcpImpersonationAccessToken accessToken;
    try {
      accessToken = await _generateImpersonatedAccessToken(
        federatedToken: federatedToken,
        serviceAccountEmail: serviceAccountEmail,
        workloadIdentity: resolveGcpWorkloadIdentitySettings(
          source: workloadIdentitySource,
        ),
      );
      steps.add(
        GcpDiagnosticStep(
          code: 'IAMCREDENTIALS_ACCESS_TOKEN_MINTED',
          status: 'success',
          message:
              'Minted a short-lived access token directly from IAMCredentials.',
          details: {'strategy': 'direct'},
        ),
      );
    } on GcpWifVerificationException catch (error) {
      return _failedResult(
        gcpProjectId: gcpProjectId,
        serviceAccountEmail: serviceAccountEmail,
        audience: audience,
        steps: steps
          ..add(
            GcpDiagnosticStep(
              code: 'IAMCREDENTIALS_ACCESS_TOKEN_MINTED',
              status: 'failed',
              message: error.message,
              details: {
                'statusCode': error.statusCode,
                'errorCode': error.code,
              },
            ),
          ),
        error: GcpDiagnosticError(
          code: error.code,
          message: error.message,
          statusCode: error.statusCode,
          guidance: error.suggestedFix?.toJson(),
        ),
      );
    }

    final projectResponse = await httpClient.get(
      Uri.parse(
        'https://cloudresourcemanager.googleapis.com/v1/projects/$gcpProjectId',
      ),
      headers: {'Authorization': 'Bearer ${accessToken.accessToken}'},
    );
    if (projectResponse.statusCode != 200) {
      return _failedResult(
        gcpProjectId: gcpProjectId,
        serviceAccountEmail: serviceAccountEmail,
        audience: audience,
        steps: steps
          ..add(
            GcpDiagnosticStep(
              code: 'PROJECT_ACCESS_CHECK',
              status: 'failed',
              message: _projectAccessMessage(
                gcpProjectId,
                projectResponse.statusCode,
              ),
              details: {
                'httpStatus': projectResponse.statusCode,
                'responseBody': _safeBodySnippet(projectResponse.body),
              },
            ),
          ),
        error: GcpDiagnosticError(
          code: _projectAccessCode(projectResponse.statusCode),
          message: _projectAccessMessage(
            gcpProjectId,
            projectResponse.statusCode,
          ),
          statusCode: projectResponse.statusCode,
          rawBody: projectResponse.body,
        ),
      );
    }

    steps.add(
      GcpDiagnosticStep(
        code: 'PROJECT_ACCESS_CHECK',
        status: 'success',
        message: 'Verified access to the target GCP project.',
        details: {'httpStatus': projectResponse.statusCode},
      ),
    );

    final trimmedBucketName = (bucketName ?? '').trim();
    if (trimmedBucketName.isNotEmpty) {
      final bucketResponse = await httpClient.get(
        Uri.parse(
          'https://storage.googleapis.com/storage/v1/b/'
          '${Uri.encodeComponent(trimmedBucketName)}',
        ),
        headers: {'Authorization': 'Bearer ${accessToken.accessToken}'},
      );

      if (bucketResponse.statusCode != 200) {
        return _failedResult(
          gcpProjectId: gcpProjectId,
          serviceAccountEmail: serviceAccountEmail,
          audience: audience,
          steps: steps
            ..add(
              GcpDiagnosticStep(
                code: 'BUCKET_ACCESS_CHECK',
                status: 'failed',
                message: _bucketAccessMessage(
                  trimmedBucketName,
                  bucketResponse.statusCode,
                ),
                details: {
                  'bucketName': trimmedBucketName,
                  'httpStatus': bucketResponse.statusCode,
                  'responseBody': _safeBodySnippet(bucketResponse.body),
                },
              ),
            ),
          error: GcpDiagnosticError(
            code: _bucketAccessCode(bucketResponse.statusCode),
            message: _bucketAccessMessage(
              trimmedBucketName,
              bucketResponse.statusCode,
            ),
            statusCode: bucketResponse.statusCode,
            rawBody: bucketResponse.body,
          ),
        );
      }

      final body = jsonDecode(bucketResponse.body) as Map<String, dynamic>;
      steps.add(
        GcpDiagnosticStep(
          code: 'BUCKET_ACCESS_CHECK',
          status: 'success',
          message: 'Verified access to the configured GCS bucket.',
          details: {
            'bucketName': trimmedBucketName,
            'location': body['location'],
            'httpStatus': bucketResponse.statusCode,
          },
        ),
      );
    }

    if (includeBucketList) {
      final listResponse = await httpClient.get(
        Uri.parse(
          'https://storage.googleapis.com/storage/v1/b'
          '?project=${Uri.encodeQueryComponent(gcpProjectId)}',
        ),
        headers: {'Authorization': 'Bearer ${accessToken.accessToken}'},
      );

      if (listResponse.statusCode != 200) {
        return _failedResult(
          gcpProjectId: gcpProjectId,
          serviceAccountEmail: serviceAccountEmail,
          audience: audience,
          steps: steps
            ..add(
              GcpDiagnosticStep(
                code: 'BUCKET_LIST_CHECK',
                status: 'failed',
                message: _bucketListMessage(
                  gcpProjectId,
                  listResponse.statusCode,
                ),
                details: {
                  'httpStatus': listResponse.statusCode,
                  'responseBody': _safeBodySnippet(listResponse.body),
                },
              ),
            ),
          error: GcpDiagnosticError(
            code: _bucketListCode(listResponse.statusCode),
            message: _bucketListMessage(gcpProjectId, listResponse.statusCode),
            statusCode: listResponse.statusCode,
            rawBody: listResponse.body,
          ),
        );
      }

      final body = jsonDecode(listResponse.body) as Map<String, dynamic>;
      final buckets = body['items'];
      steps.add(
        GcpDiagnosticStep(
          code: 'BUCKET_LIST_CHECK',
          status: 'success',
          message:
              'Listed buckets in the target project through the impersonated identity.',
          details: {
            'httpStatus': listResponse.statusCode,
            'bucketCount': buckets is List ? buckets.length : 0,
          },
        ),
      );
    }

    return GcpImpersonationDiagnosticResult(
      success: true,
      gcpProjectId: gcpProjectId,
      serviceAccountEmail: serviceAccountEmail,
      audience: audience,
      steps: steps,
    );
  }

  Future<String> _exchangeProjectedTokenForFederatedToken({
    required String projectedToken,
    required String audience,
  }) async {
    final response = await httpClient.post(
      Uri.parse('https://sts.googleapis.com/v1/token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'grant_type': 'urn:ietf:params:oauth:grant-type:token-exchange',
        'subject_token_type': 'urn:ietf:params:oauth:token-type:jwt',
        'requested_token_type': 'urn:ietf:params:oauth:token-type:access_token',
        'audience': audience,
        'scope': 'https://www.googleapis.com/auth/cloud-platform',
        'subject_token': projectedToken,
      }),
    );

    if (response.statusCode != 200) {
      throw Exception(
        'GCP STS token exchange failed: ${response.statusCode} ${response.body}. '
        'Verify the Workload Identity provider audience is configured correctly.',
      );
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return body['access_token'] as String;
  }

  Future<GcpImpersonationAccessToken> _generateImpersonatedAccessToken({
    required String federatedToken,
    required String serviceAccountEmail,
    required GcpWorkloadIdentitySettings workloadIdentity,
  }) async {
    final response = await httpClient.post(
      Uri.parse(
        'https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/'
        '${Uri.encodeComponent(serviceAccountEmail)}:generateAccessToken',
      ),
      headers: {
        'Authorization': 'Bearer $federatedToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'scope': ['https://www.googleapis.com/auth/cloud-platform'],
        'lifetime': '3600s',
      }),
    );

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return GcpImpersonationAccessToken(
        accessToken: body['accessToken'] as String,
        audience: workloadIdentity.audience,
        usedDelegates: false,
      );
    }

    if (response.statusCode == 403) {
      throw buildGcpWifImpersonationDeniedException(
        serviceAccountEmail: serviceAccountEmail,
        workloadIdentity: workloadIdentity,
        subject: _resolveGkeServiceAccountSubject(),
        upstreamStatusCode: response.statusCode,
        upstreamBody: response.body,
      );
    }

    throw Exception(
      'GCP SA impersonation failed: ${response.statusCode} ${response.body}',
    );
  }

  static Future<String> _defaultProjectedTokenLoader() async {
    final tokenFile = File(projectedTokenPath);
    if (!await tokenFile.exists()) {
      throw Exception(
        'GKE SA token not found at "$projectedTokenPath". '
        'Ensure the pod has the service account token mounted.',
      );
    }

    return (await tokenFile.readAsString()).trim();
  }

  String _resolveGkeServiceAccountSubject() {
    final subject = (Platform.environment['GKE_SERVICE_ACCOUNT_SUBJECT'] ?? '')
        .trim();
    return subject.isEmpty ? _defaultGkeServiceAccountSubject : subject;
  }

  GcpImpersonationDiagnosticResult _failedResult({
    required String gcpProjectId,
    required String serviceAccountEmail,
    required String audience,
    required List<GcpDiagnosticStep> steps,
    required GcpDiagnosticError error,
  }) {
    return GcpImpersonationDiagnosticResult(
      success: false,
      gcpProjectId: gcpProjectId,
      serviceAccountEmail: serviceAccountEmail,
      audience: audience,
      steps: steps,
      error: error,
    );
  }

  String _projectAccessCode(int statusCode) {
    switch (statusCode) {
      case 403:
        return 'PROJECT_ACCESS_DENIED';
      case 404:
        return 'PROJECT_NOT_FOUND';
      default:
        return 'PROJECT_ACCESS_CHECK_FAILED';
    }
  }

  String _projectAccessMessage(String gcpProjectId, int statusCode) {
    switch (statusCode) {
      case 403:
        return 'The impersonated service account lacks project access for "$gcpProjectId".';
      case 404:
        return 'GCP project "$gcpProjectId" was not found.';
      default:
        return 'Project access check failed for "$gcpProjectId".';
    }
  }

  String _bucketAccessCode(int statusCode) {
    switch (statusCode) {
      case 403:
        return 'BUCKET_ACCESS_DENIED';
      case 404:
        return 'BUCKET_NOT_FOUND';
      default:
        return 'BUCKET_ACCESS_CHECK_FAILED';
    }
  }

  String _bucketAccessMessage(String bucketName, int statusCode) {
    switch (statusCode) {
      case 403:
        return 'The impersonated service account cannot access bucket "$bucketName".';
      case 404:
        return 'Bucket "$bucketName" was not found.';
      default:
        return 'Bucket access check failed for "$bucketName".';
    }
  }

  String _bucketListCode(int statusCode) {
    switch (statusCode) {
      case 403:
        return 'BUCKET_LIST_DENIED';
      case 404:
        return 'BUCKET_LIST_PROJECT_NOT_FOUND';
      default:
        return 'BUCKET_LIST_CHECK_FAILED';
    }
  }

  String _bucketListMessage(String gcpProjectId, int statusCode) {
    switch (statusCode) {
      case 403:
        return 'The impersonated service account cannot list buckets in "$gcpProjectId".';
      case 404:
        return 'Bucket-list project "$gcpProjectId" was not found.';
      default:
        return 'Bucket list check failed for "$gcpProjectId".';
    }
  }

  String _safeBodySnippet(String body) {
    final trimmed = body.trim();
    if (trimmed.length <= 500) {
      return trimmed;
    }
    return '${trimmed.substring(0, 500)}...';
  }
}
