import 'dart:convert';

import 'package:dartcloudfunctions_core/services/firebase_admin_helper.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:test/test.dart';

void main() {
  group('FirebaseAdminHelper', () {
    setUp(FirebaseApp.resetForTests);
    tearDown(FirebaseApp.resetForTests);

    test('uses a refreshed FirebaseApp access token for admin calls', () async {
      final firebaseApp = await FirebaseApp.initializeAppWithEnvironmentVariables(
        apiKey: 'test-api-key',
        authdomain: 'test-project.firebaseapp.com',
        projectId: 'test-project',
        messagingSenderId: 'test-sender',
        bucketName: 'test-project.appspot.com',
        appId: 'test-app-id',
      );

      firebaseApp
        ..accessToken = 'fresh-access-token'
        ..tokenExpiryTime = DateTime.now().add(const Duration(hours: 1));

      final auth = firebaseApp.getAuth()..accessToken = 'stale-access-token';

      late http.BaseRequest capturedRequest;
      final helper = FirebaseAdminHelper(
        auth,
        httpClient: _FakeHttpClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'users': [
                {'localId': 'target-user'},
              ],
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );

      final user = await helper.getUserByUid('target-user');

      expect(user['localId'], 'target-user');
      expect(
        capturedRequest.headers['Authorization'],
        'Bearer fresh-access-token',
      );
      expect(auth.accessToken, 'fresh-access-token');
    });
  });
}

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
