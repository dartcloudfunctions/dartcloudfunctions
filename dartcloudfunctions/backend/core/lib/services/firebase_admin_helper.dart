import 'dart:convert';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';

/// Helper class for Firebase Admin operations not directly exposed in the SDK
/// Uses Firebase Admin REST API with service account authentication
class FirebaseAdminHelper {
  final FirebaseAuth _auth;
  final http.Client _httpClient;

  FirebaseAdminHelper(this._auth, {http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client();

  /// Get the current access token (refresh if needed)
  Future<String> _getAccessToken() async {
    final firebaseApp = _auth.firebaseApp;
    if (firebaseApp != null) {
      final refreshedToken = await firebaseApp.getValidAccessToken();
      final normalizedToken = refreshedToken?.trim();
      if (normalizedToken != null && normalizedToken.isNotEmpty) {
        _auth.accessToken = normalizedToken;
        return normalizedToken;
      }
    }

    final accessToken = _auth.accessToken?.trim();
    if (accessToken == null || accessToken.isEmpty) {
      throw Exception(
        'No access token available. Ensure service account is configured.',
      );
    }
    return accessToken;
  }

  /// Set custom user claims (role, organizationId, etc.)
  ///
  /// Example:
  /// ```dart
  /// await setCustomUserClaims('user123', {
  ///   'role': 'admin',
  ///   'organizationId': 'org_xyz',
  /// });
  /// ```
  Future<void> setCustomUserClaims(
    String uid,
    Map<String, dynamic> claims,
  ) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'localId': uid,
          'customAttributes': jsonEncode(claims),
        }),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(
          'Failed to set custom claims: ${error['error']?['message'] ?? response.body}',
        );
      }

      print('✅ Custom claims set for user $uid: $claims');
    } catch (e) {
      print('❌ Error setting custom claims: $e');
      rethrow;
    }
  }

  /// Get user by UID (admin operation)
  Future<Map<String, dynamic>> getUserByUid(String uid) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:lookup',
        legacyPath: '/accounts:lookup',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'localId': [uid],
        }),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to get user: ${response.body}');
      }

      final data = jsonDecode(response.body);
      final users = data['users'] as List<dynamic>?;

      if (users == null || users.isEmpty) {
        throw Exception('User not found');
      }

      return users.first as Map<String, dynamic>;
    } catch (e) {
      print('❌ Error getting user: $e');
      rethrow;
    }
  }

  /// Delete user by UID (admin operation)
  /// Use this instead of deleteFirebaseUser() when you need to delete any user
  Future<void> deleteUserByUid(String uid) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:delete',
        legacyPath: '/accounts:delete',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid}),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(
          'Failed to delete user: ${error['error']?['message'] ?? response.body}',
        );
      }

      print('✅ User deleted: $uid');
    } catch (e) {
      print('❌ Error deleting user: $e');
      rethrow;
    }
  }

  /// Update user email (admin operation)
  Future<void> updateUserEmail(String uid, String newEmail) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid, 'email': newEmail}),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to update email: ${response.body}');
      }

      print('✅ Email updated for user $uid: $newEmail');
    } catch (e) {
      print('❌ Error updating email: $e');
      rethrow;
    }
  }

  /// Update user password (admin operation)
  Future<void> updateUserPassword(String uid, String newPassword) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid, 'password': newPassword}),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to update password: ${response.body}');
      }

      print('✅ Password updated for user $uid');
    } catch (e) {
      print('❌ Error updating password: $e');
      rethrow;
    }
  }

  /// Disable user account (admin operation)
  Future<void> disableUser(String uid) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid, 'disableUser': true}),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to disable user: ${response.body}');
      }

      print('✅ User disabled: $uid');
    } catch (e) {
      print('❌ Error disabling user: $e');
      rethrow;
    }
  }

  /// Enable user account (admin operation)
  Future<void> enableUser(String uid) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'localId': uid, 'disableUser': false}),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to enable user: ${response.body}');
      }

      print('✅ User enabled: $uid');
    } catch (e) {
      print('❌ Error enabling user: $e');
      rethrow;
    }
  }

  /// List all users (paginated)
  Future<List<Map<String, dynamic>>> listUsers({
    int maxResults = 1000,
    String? nextPageToken,
  }) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:batchGet',
        legacyPath: '/accounts:batchGet',
      );

      final body = <String, dynamic>{'maxResults': maxResults};

      if (nextPageToken != null) {
        body['nextPageToken'] = nextPageToken;
      }

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to list users: ${response.body}');
      }

      final data = jsonDecode(response.body);
      return List<Map<String, dynamic>>.from(data['users'] ?? []);
    } catch (e) {
      print('❌ Error listing users: $e');
      rethrow;
    }
  }

  /// Get user's custom claims
  Future<Map<String, dynamic>?> getCustomUserClaims(String uid) async {
    try {
      final user = await getUserByUid(uid);
      final customAttributes = user['customAttributes'] as String?;

      if (customAttributes == null || customAttributes.isEmpty) {
        return null;
      }

      return jsonDecode(customAttributes) as Map<String, dynamic>;
    } catch (e) {
      print('❌ Error getting custom claims: $e');
      return null;
    }
  }

  /// Revoke refresh tokens for a user (force re-authentication)
  Future<void> revokeRefreshTokens(String uid) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:update',
        legacyPath: '/accounts:update',
      );

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'localId': uid,
          'validSince': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        }),
      );

      if (response.statusCode != 200) {
        throw Exception('Failed to revoke tokens: ${response.body}');
      }

      print('✅ Refresh tokens revoked for user: $uid');
    } catch (e) {
      print('❌ Error revoking tokens: $e');
      rethrow;
    }
  }

  /// Create user with email and password (admin operation)
  /// Use this if you need to create users without them signing up
  Future<String> createUser({
    required String email,
    required String password,
    String? displayName,
    bool emailVerified = false,
  }) async {
    try {
      final accessToken = await _getAccessToken();

      final url = _identityToolkitUri(
        projectScopedPath: '/accounts:signUp',
        legacyPath: '/accounts:signUp',
      );

      final body = <String, dynamic>{
        'email': email,
        'password': password,
        'emailVerified': emailVerified,
      };

      if (displayName != null) {
        body['displayName'] = displayName;
      }

      final response = await _httpClient.post(
        url,
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body),
      );

      if (response.statusCode != 200) {
        final error = jsonDecode(response.body);
        throw Exception(
          'Failed to create user: ${error['error']?['message'] ?? response.body}',
        );
      }

      final data = jsonDecode(response.body);
      final uid = data['localId'] as String;

      print('✅ User created: $uid');
      return uid;
    } catch (e) {
      print('❌ Error creating user: $e');
      rethrow;
    }
  }

  void dispose() {
    _httpClient.close();
  }

  Uri _identityToolkitUri({
    required String projectScopedPath,
    required String legacyPath,
  }) {
    final projectId = _auth.projectId?.trim();
    if (projectId != null && projectId.isNotEmpty) {
      return Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/projects/$projectId$projectScopedPath',
      );
    }

    final apiKey = _auth.apiKey?.trim();
    if (apiKey == null || apiKey.isEmpty) {
      throw Exception(
        'FirebaseAuth is missing both projectId and apiKey for Identity Toolkit calls.',
      );
    }

    return Uri.parse(
      'https://identitytoolkit.googleapis.com/v1$legacyPath?key=$apiKey',
    );
  }
}
