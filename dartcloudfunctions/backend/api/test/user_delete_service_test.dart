import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/users/avatar_service.dart';
import 'package:dartcloudfunctions_api/modules/users/users_service.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:test/test.dart';

void main() {
  group('UserService.deleteUser', () {
    test('cleans up local rows when Firebase user is already absent', () async {
      final pool = _RecordingPostgresPool(userRows: [_userRow()]);
      final firebaseAuth = _FakeFirebaseAuth(
        deleteError: FirebaseAuthException(
          code: 'USER_NOT_FOUND',
          message: 'No user record found for the given identifier.',
        ),
      );
      final avatarService = _RecordingAvatarService();
      final service = _userService(pool, firebaseAuth, avatarService);

      await service.deleteUser('uid-1');

      expect(avatarService.deletedObjects, ['avatars/uid-1.png']);
      expect(pool.queries, [
        contains('SELECT * FROM users'),
        contains('DELETE FROM connected_devices'),
        contains('DELETE FROM user_product_tours'),
        contains('DELETE FROM tenant_users'),
        contains('DELETE FROM users'),
      ]);
      expect(pool.substitutionValues.last, {'uid': 'uid-1'});
    });

    test('does not cleanup local rows on Firebase permission errors', () async {
      final pool = _RecordingPostgresPool(userRows: [_userRow()]);
      final firebaseAuth = _FakeFirebaseAuth(
        deleteError: FirebaseAuthException(
          code: 'INSUFFICIENT_PERMISSION',
          message: 'Missing permission to delete Firebase users.',
        ),
      );
      final service = _userService(
        pool,
        firebaseAuth,
        _RecordingAvatarService(),
      );

      await expectLater(
        service.deleteUser('uid-1'),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'INSUFFICIENT_PERMISSION',
          ),
        ),
      );

      expect(pool.queries, [contains('SELECT * FROM users')]);
    });
  });
}

UserService _userService(
  PostgresPool pool,
  FirebaseAuth firebaseAuth,
  AvatarService avatarService,
) {
  final config = AppConfiguration.forTesting();
  return UserService(
    avatarService,
    firebaseAuth,
    pool,
    BrevoEmailService(apiKey: 'test-key'),
    config,
  );
}

Map<String, dynamic> _userRow() {
  final now = DateTime.utc(2026, 7, 27);
  return {
    'id': 42,
    'uid': 'uid-1',
    'email': 'user@example.com',
    'display_name': 'Test User',
    'role': 'owner',
    'user_type': 'individual',
    'is_active': true,
    'photo_url': 'avatars/uid-1.png',
    'created_at': now,
    'updated_at': now,
  };
}

class _RecordingPostgresPool extends PostgresPool {
  _RecordingPostgresPool({required this.userRows})
    : super(config: AppConfiguration.forTesting());

  final List<Map<String, dynamic>> userRows;
  final List<String> queries = [];
  final List<Map<String, dynamic>> substitutionValues = [];

  @override
  Future<List<Map<String, dynamic>>> queryUser(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    queries.add(query);
    this.substitutionValues.add(substitutionValues ?? const {});

    if (query.contains('SELECT * FROM users')) {
      return userRows;
    }
    return const [];
  }
}

class _FakeFirebaseAuth extends FirebaseAuth {
  _FakeFirebaseAuth({this.deleteError}) : super(apiKey: 'test-api-key');

  final Object? deleteError;

  @override
  Future<void> deleteUserByUid(String uid) async {
    final error = deleteError;
    if (error != null) {
      throw error;
    }
  }
}

class _RecordingAvatarService extends AvatarService {
  _RecordingAvatarService()
    : super(
        bucketName: 'test-bucket',
        authClientFactory: () async =>
            throw StateError('Unexpected auth client request'),
      );

  final List<String> deletedObjects = [];

  @override
  Future<void> deleteObject(String objectPath) async {
    deletedObjects.add(objectPath);
  }
}
