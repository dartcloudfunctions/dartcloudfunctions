import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/integration/gcp_impersonation_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/gcp_wif_remediation.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:test/test.dart';

void main() {
  group('GcpImpersonationService', () {
    test('mints an access token directly when IAMCredentials allows it', () async {
      final iamRequests = <Map<String, dynamic>>[];
      final service = GcpImpersonationService(
        projectedTokenLoader: () async => 'projected-ksa-token',
        httpClient: _FakeHttpClient((request) async {
          final url = request.url.toString();

          if (url == 'https://sts.googleapis.com/v1/token') {
            final body =
                jsonDecode(await request.finalize().bytesToString())
                    as Map<String, dynamic>;
            expect(
              body['audience'],
              '//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/providers/dcf-provider',
            );
            return http.Response(
              jsonEncode({'access_token': 'federated'}),
              200,
            );
          }

          if (url.contains(':generateAccessToken')) {
            final body =
                jsonDecode(await request.finalize().bytesToString())
                    as Map<String, dynamic>;
            iamRequests.add(body);
            expect(request.headers['Authorization'], 'Bearer federated');
            return http.Response(
              jsonEncode({'accessToken': 'impersonated-access-token'}),
              200,
            );
          }

          throw StateError('Unexpected request: $url');
        }),
      );

      final token = await service
          .exchangeProjectedKubernetesTokenForAccessToken(
            serviceAccountEmail:
                'dcf-worker@customer-project.iam.gserviceaccount.com',
            workloadIdentitySource: _gcpBody(),
          );

      expect(token.accessToken, 'impersonated-access-token');
      expect(
        token.audience,
        '//iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/providers/dcf-provider',
      );
      expect(token.usedDelegates, isFalse);
      expect(iamRequests, hasLength(1));
      expect(iamRequests.single['delegates'], isNull);
    });

    test(
      'returns workload identity guidance when IAMCredentials denies impersonation',
      () async {
        final service = GcpImpersonationService(
          projectedTokenLoader: () async => 'projected-ksa-token',
          httpClient: _FakeHttpClient((request) async {
            final url = request.url.toString();

            if (url == 'https://sts.googleapis.com/v1/token') {
              return http.Response(
                jsonEncode({'access_token': 'federated'}),
                200,
              );
            }

            if (url.contains(':generateAccessToken')) {
              return http.Response(_permissionDeniedBody, 403);
            }

            throw StateError('Unexpected request: $url');
          }),
        );

        await expectLater(
          () => service.exchangeProjectedKubernetesTokenForAccessToken(
            serviceAccountEmail:
                'dcf-worker@customer-project.iam.gserviceaccount.com',
            workloadIdentitySource: _gcpBody(),
          ),
          throwsA(
            isA<GcpWifVerificationException>()
                .having(
                  (error) => error.code,
                  'code',
                  'WORKLOAD_IDENTITY_BINDING_MISSING',
                )
                .having(
                  (error) => error.suggestedFix?.role,
                  'role',
                  'roles/iam.workloadIdentityUser',
                )
                .having(
                  (error) => error.suggestedFix?.member ?? '',
                  'member',
                  contains(
                    'principal://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/subject/',
                  ),
                ),
          ),
        );
      },
    );

    test(
      'returns full diagnostic steps for the project, bucket, and bucket list checks',
      () async {
        final requests = <String>[];
        final service = GcpImpersonationService(
          projectedTokenLoader: () async => 'projected-ksa-token',
          httpClient: _FakeHttpClient((request) async {
            final url = request.url.toString();
            requests.add(url);

            if (url == 'https://sts.googleapis.com/v1/token') {
              return http.Response(
                jsonEncode({'access_token': 'federated'}),
                200,
              );
            }

            if (url.contains(':generateAccessToken')) {
              return http.Response(
                jsonEncode({'accessToken': 'impersonated-access-token'}),
                200,
              );
            }

            if (url ==
                'https://cloudresourcemanager.googleapis.com/v1/projects/customer-project') {
              return http.Response(
                jsonEncode({'projectId': 'customer-project'}),
                200,
              );
            }

            if (url ==
                'https://storage.googleapis.com/storage/v1/b/customer-bucket') {
              return http.Response(
                jsonEncode({
                  'name': 'customer-bucket',
                  'location': 'US-CENTRAL1',
                }),
                200,
              );
            }

            if (url ==
                'https://storage.googleapis.com/storage/v1/b?project=customer-project') {
              return http.Response(
                jsonEncode({
                  'items': [
                    {'name': 'customer-bucket'},
                    {'name': 'runner-startup-script'},
                  ],
                }),
                200,
              );
            }

            throw StateError('Unexpected request: $url');
          }),
        );

        final result = await service.runDiagnostic(
          gcpProjectId: 'customer-project',
          serviceAccountEmail:
              'dcf-worker@customer-project.iam.gserviceaccount.com',
          workloadIdentitySource: _gcpBody(),
          bucketName: 'customer-bucket',
          includeBucketList: true,
        );

        expect(result.success, isTrue);
        expect(
          result.steps.map((step) => step.code),
          equals(const [
            'PROJECTED_TOKEN_LOADED',
            'STS_TOKEN_EXCHANGED',
            'IAMCREDENTIALS_ACCESS_TOKEN_MINTED',
            'PROJECT_ACCESS_CHECK',
            'BUCKET_ACCESS_CHECK',
            'BUCKET_LIST_CHECK',
          ]),
        );
        expect(result.error, isNull);
        expect(
          requests,
          contains(
            'https://storage.googleapis.com/storage/v1/b?project=customer-project',
          ),
        );
      },
    );

    test(
      'returns a structured diagnostic failure when workload identity binding is missing',
      () async {
        final service = GcpImpersonationService(
          projectedTokenLoader: () async => 'projected-ksa-token',
          httpClient: _FakeHttpClient((request) async {
            final url = request.url.toString();

            if (url == 'https://sts.googleapis.com/v1/token') {
              return http.Response(
                jsonEncode({'access_token': 'federated'}),
                200,
              );
            }

            if (url.contains(':generateAccessToken')) {
              return http.Response(_permissionDeniedBody, 403);
            }

            throw StateError('Unexpected request: $url');
          }),
        );

        final result = await service.runDiagnostic(
          gcpProjectId: 'customer-project',
          serviceAccountEmail:
              'dcf-worker@customer-project.iam.gserviceaccount.com',
          workloadIdentitySource: _gcpBody(),
        );

        expect(result.success, isFalse);
        expect(result.error?.code, 'WORKLOAD_IDENTITY_BINDING_MISSING');
        expect(
          result.error?.guidance?['command'],
          contains('roles/iam.workloadIdentityUser'),
        );
        expect(
          result.error?.guidance?['member'],
          contains(
            'principal://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/dcf-pool/subject/',
          ),
        );
        expect(result.steps.last.code, 'IAMCREDENTIALS_ACCESS_TOKEN_MINTED');
        expect(result.steps.last.status, 'failed');
      },
    );
  });
}

Map<String, dynamic> _gcpBody() => {
  'gcpProjectId': 'customer-project',
  'serviceAccountEmail': 'dcf-worker@customer-project.iam.gserviceaccount.com',
  'workloadIdentityProjectNumber': '123456789012',
  'workloadIdentityPool': 'dcf-pool',
  'workloadIdentityProvider': 'dcf-provider',
};

const _permissionDeniedBody = '''
{
  "error": {
    "code": 403,
    "message": "Permission 'iam.serviceAccounts.getAccessToken' denied on resource (or it may not exist).",
    "status": "PERMISSION_DENIED",
    "details": [
      {
        "@type": "type.googleapis.com/google.rpc.ErrorInfo",
        "reason": "IAM_PERMISSION_DENIED",
        "domain": "iam.googleapis.com",
        "metadata": {
          "permission": "iam.serviceAccounts.getAccessToken"
        }
      }
    ]
  }
}
''';

final class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([response.bodyBytes]),
      response.statusCode,
      headers: response.headers,
      request: request,
      reasonPhrase: response.reasonPhrase,
    );
  }
}
