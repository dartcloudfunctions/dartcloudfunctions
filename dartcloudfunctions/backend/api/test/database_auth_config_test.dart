import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:test/test.dart';

void main() {
  group('database proxy config', () {
    test('builds testing config via proxy', () {
      final config = AppConfiguration.forTesting(
        dbProxyHost: '127.0.0.1',
        dbProxyPort: 5432,
        dbUsername: 'runtime-user',
      );

      expect(config.dbProxyHost, '127.0.0.1');
      expect(config.dbProxyPort, 5432);
      expect(config.dbUsername, 'runtime-user');
      expect(config.useCloudSqlProxy, isTrue);
      expect(config.dbPoolMaxConnections, 1);
      expect(config.dbPoolIdleTimeout, const Duration(seconds: 60));
      expect(config.dbPoolMaxLifetime, const Duration(minutes: 10));
    });

    test('uses conservative production pool defaults', () {
      final config = AppConfiguration.forTesting(environment: 'production');

      expect(config.dbPoolMaxConnections, 3);
      expect(config.dbPoolIdleTimeout, const Duration(seconds: 60));
      expect(config.dbPoolMaxLifetime, const Duration(minutes: 30));
    });

    test('allows explicit pool overrides in testing config', () {
      final config = AppConfiguration.forTesting(
        dbPoolMaxConnections: 2,
        dbPoolIdleTimeout: const Duration(seconds: 45),
        dbPoolMaxLifetime: const Duration(minutes: 20),
      );

      expect(config.dbPoolMaxConnections, 2);
      expect(config.dbPoolIdleTimeout, const Duration(seconds: 45));
      expect(config.dbPoolMaxLifetime, const Duration(minutes: 20));
    });

    test('keeps IntelliToggle runtime metadata with testing config', () {
      final config = AppConfiguration.forTesting(
        environment: 'production',
        intelliToggleApiUrl: 'https://api.intellitoggle.com',
        intelliToggleAdminClientId: 'admin-client',
        intelliToggleAdminClientSecret: 'admin-secret',
        intelliToggleProjectId: 'proj_dcf',
        intelliToggleEnvironment: 'production',
      );

      expect(config.intelliToggleApiUrl, 'https://api.intellitoggle.com');
      expect(config.intelliToggleAdminClientId, 'admin-client');
      expect(config.intelliToggleAdminClientSecret, 'admin-secret');
      expect(config.intelliToggleProjectId, 'proj_dcf');
      expect(config.intelliToggleEnvironment, 'production');
    });

    test('requires proxy host in testing config', () {
      expect(
        () => AppConfiguration.forTesting(dbProxyHost: ''),
        throwsA(isA<StateError>()),
      );
    });
  });
}
