import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';
import 'package:test/test.dart';

void main() {
  group('PostgresNotificationRepository error propagation', () {
    test(
      'preserves DatabaseConnectionException for push-token writes',
      () async {
        final dbError = DatabaseConnectionException(
          'Missing required tables in user_profiles: notification_device_tokens',
          code: 'SCHEMA_MISSING_TABLES',
        );
        final repo = PostgresNotificationRepository(
          _ThrowingPostgresPool(userError: dbError),
        );

        await expectLater(
          repo.upsertDeviceToken(_sampleToken()),
          throwsA(
            isA<DatabaseConnectionException>()
                .having((e) => e.code, 'code', 'SCHEMA_MISSING_TABLES')
                .having(
                  (e) => e.message,
                  'message',
                  contains('notification_device_tokens'),
                ),
          ),
        );
      },
    );

    test(
      'wraps raw errors into DatabaseConnectionException for push-token writes',
      () async {
        final rawError = StateError(
          'permission denied for table notification_device_tokens',
        );
        final repo = PostgresNotificationRepository(
          _ThrowingPostgresPool(userError: rawError),
        );

        await expectLater(
          repo.upsertDeviceToken(_sampleToken()),
          throwsA(
            isA<DatabaseConnectionException>()
                .having((e) => e.code, 'code', 'QUERY_FAILED')
                .having(
                  (e) => e.message,
                  'message',
                  'Failed to save notification device token',
                )
                .having((e) => e.cause, 'cause', same(rawError)),
          ),
        );
      },
    );
  });
}

NotificationDeviceToken _sampleToken() {
  final now = DateTime.utc(2026, 4, 3);
  return NotificationDeviceToken(
    id: 'token-1',
    tenantId: 'tenant-1',
    userId: 'user-1',
    deviceId: 'device-1',
    token: 'push-token-1',
    platform: 'web',
    deviceName: 'Chrome',
    deviceType: 'desktop',
    endpoint: null,
    userAgent: 'test',
    isActive: true,
    lastSeenAt: now,
    createdAt: now,
    updatedAt: now,
  );
}

class _ThrowingPostgresPool extends PostgresPool {
  final Object? userError;

  _ThrowingPostgresPool({this.userError})
    : super(config: AppConfiguration.forTesting());

  @override
  Future<List<Map<String, dynamic>>> queryApp(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> queryUser(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    if (userError != null) {
      throw userError!;
    }
    return const [];
  }
}
