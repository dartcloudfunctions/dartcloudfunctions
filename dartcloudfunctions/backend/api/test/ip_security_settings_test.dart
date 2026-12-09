import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/ip_security_model.dart';
import 'package:dartcloudfunctions_infra/persistence/ip_security_repository_impl.dart';
import 'package:test/test.dart';

void main() {
  group('IpSecuritySettings', () {
    test('uses the documented API enum values', () {
      final settings = IpSecuritySettings(
        mode: IpMode.allowListed,
        allowedIps: ['10.0.0.5'],
      );

      expect(settings.toJson(), {
        'mode': 'ALLOW_LISTED',
        'allowed_ips': ['10.0.0.5'],
      });
    });

    test('parses contract and legacy mode values', () {
      expect(
        IpSecuritySettings.fromJson({
          'mode': 'ALLOW_LISTED',
          'allowed_ips': ['10.0.0.5'],
        }).mode,
        IpMode.allowListed,
      );

      expect(
        IpSecuritySettings.fromDbRow({
          'mode': 'ALLOWLISTED',
          'allowed_ips': ['10.0.0.5'],
        }).mode,
        IpMode.allowListed,
      );
    });

    test('parses Postgres text-array rows', () {
      final settings = IpSecuritySettings.fromDbRow({
        'mode': 'ALLOW_LISTED',
        'allowed_ips': '{"10.0.0.5","192.168.1.0/24"}',
      });

      expect(settings.mode, IpMode.allowListed);
      expect(settings.allowedIps, ['10.0.0.5', '192.168.1.0/24']);
    });
  });

  group('PostgresIpSecurityRepository', () {
    test('returns defaults for new tenants', () async {
      final pool = _RecordingPostgresPool(selectRows: const []);
      final repo = PostgresIpSecurityRepository(pool);

      final settings = await repo.getSettings('tenant-1');

      expect(settings.mode, IpMode.allowAll);
      expect(settings.allowedIps, isEmpty);
      expect(pool.queries.single, contains('SELECT mode, allowed_ips'));
      expect(pool.queries.single, contains('public.ip_security_settings'));
    });

    test('persists the documented allow-listed mode value', () async {
      final pool = _RecordingPostgresPool(selectRows: const []);
      final repo = PostgresIpSecurityRepository(pool);

      await repo.updateSettings(
        'tenant-1',
        IpSecuritySettings(mode: IpMode.allowListed, allowedIps: ['10.0.0.5']),
      );

      expect(
        pool.queries.single,
        contains('INSERT INTO public.ip_security_settings'),
      );
      expect(pool.substitutionValues.last['mode'], 'ALLOW_LISTED');
      expect(pool.substitutionValues.last['allowed_ips'], ['10.0.0.5']);
    });
  });
}

class _RecordingPostgresPool extends PostgresPool {
  _RecordingPostgresPool({required this.selectRows})
    : super(config: AppConfiguration.forTesting());

  final List<Map<String, dynamic>> selectRows;
  final List<String> queries = [];
  final List<Map<String, dynamic>> substitutionValues = [];

  @override
  Future<List<Map<String, dynamic>>> queryApp(
    String query, {
    Map<String, dynamic>? substitutionValues,
    int maxRetries = 3,
  }) async {
    queries.add(query);
    this.substitutionValues.add(substitutionValues ?? const {});

    if (query.contains('SELECT mode, allowed_ips')) {
      return selectRows;
    }

    return const [];
  }
}
