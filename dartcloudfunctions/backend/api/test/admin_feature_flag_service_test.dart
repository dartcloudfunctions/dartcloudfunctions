import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_catalog.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_service.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/intellitoggle_admin_client.dart';
import 'package:test/test.dart';

void main() {
  group('AdminFeatureFlagService', () {
    test(
      'lists only DartCloudFunctions-owned flags with remote state',
      () async {
        final client = _FakeIntelliToggleAdminClient(
          remoteFlags: [
            {
              'key': 'limits.global.max_projects',
              'defaultValue': 5,
              'status': 'active',
              'updatedAt': '2026-04-25T00:00:00Z',
            },
            {
              'key': 'unrelated.product.flag',
              'defaultValue': true,
              'status': 'active',
            },
          ],
        );

        final result = await AdminFeatureFlagService(
          client,
        ).listFlags(environment: 'production');
        final flags = result['data'] as List<dynamic>;

        expect(flags, hasLength(DcfAdminFeatureFlagCatalog.definitions.length));
        expect(
          flags.map((flag) => (flag as Map<String, dynamic>)['key']),
          containsAll([
            'limits.global.max_projects',
            'limits.project.max_functions',
            'limits.project.max_default_functions',
            'features.compute.can_deploy',
          ]),
        );

        final maxProjects = flags.cast<Map<String, dynamic>>().firstWhere(
          (flag) => flag['key'] == 'limits.global.max_projects',
        );
        expect(maxProjects['configured'], isTrue);
        expect(maxProjects['currentValue'], 5);
        expect(maxProjects['enabled'], isTrue);

        final canDeploy = flags.cast<Map<String, dynamic>>().firstWhere(
          (flag) => flag['key'] == 'features.compute.can_deploy',
        );
        expect(canDeploy['configured'], isFalse);
        expect(canDeploy['currentValue'], isTrue);
        expect(canDeploy['enabled'], isFalse);
      },
    );

    test('bootstraps only missing catalog flags', () async {
      final client = _FakeIntelliToggleAdminClient(
        remoteFlags: [
          {'key': 'limits.global.max_projects', 'defaultValue': -1},
        ],
      );

      final result = await AdminFeatureFlagService(
        client,
      ).bootstrapMissingFlags(environment: 'production');

      expect(result['skipped'], ['limits.global.max_projects']);
      expect(client.createdFlags, hasLength(3));
      expect(
        client.createdFlags.map((flag) => flag['key']),
        containsAll([
          'limits.project.max_functions',
          'limits.project.max_default_functions',
          'features.compute.can_deploy',
        ]),
      );
    });

    test('rejects flags outside the DartCloudFunctions catalog', () async {
      final service = AdminFeatureFlagService(_FakeIntelliToggleAdminClient());

      expect(
        () => service.updateFlag('unrelated.product.flag', {
          'defaultValue': true,
        }),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}

class _FakeIntelliToggleAdminClient extends IntelliToggleAdminClient {
  final List<Map<String, dynamic>> remoteFlags;
  final List<Map<String, dynamic>> createdFlags = [];

  _FakeIntelliToggleAdminClient({this.remoteFlags = const []})
    : super(config: AppConfiguration.forTesting());

  @override
  Future<Map<String, dynamic>> listFlags({String? environment}) async {
    return {'data': remoteFlags};
  }

  @override
  Future<Map<String, dynamic>> createFlag(
    Map<String, dynamic> body, {
    String? environment,
  }) async {
    createdFlags.add(body);
    return {'data': body};
  }
}
