// dartcloudfunctions_infra/lib/persistence/ip_security_repository_impl.dart

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/ip_security_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class PostgresIpSecurityRepository implements IpSecurityRepository {
  final PostgresPool _dbPool;

  PostgresIpSecurityRepository(this._dbPool);

  @override
  Future<IpSecuritySettings> getSettings(String tenantId) async {
    try {
      final result = await _dbPool.queryApp(
        'SELECT mode, allowed_ips FROM public.ip_security_settings WHERE tenant_id = @tid',
        substitutionValues: {'tid': tenantId},
      );

      if (result.isEmpty) {
        return IpSecuritySettings(mode: IpMode.allowAll, allowedIps: []);
      }

      return IpSecuritySettings.fromDbRow(result.first);
    } catch (e) {
      print('Error fetching IP settings for tenant $tenantId: $e');
      throw Exception('Failed to load IP security settings');
    }
  }

  @override
  Future<void> updateSettings(
    String tenantId,
    IpSecuritySettings settings,
  ) async {
    try {
      await _dbPool.queryApp(
        '''
        INSERT INTO public.ip_security_settings (tenant_id, mode, allowed_ips, updated_at)
        VALUES (@tid, @mode, @allowed_ips::text[], NOW())
        ON CONFLICT (tenant_id) 
        DO UPDATE SET 
            mode = EXCLUDED.mode, 
            allowed_ips = EXCLUDED.allowed_ips,
            updated_at = NOW();
        ''',
        substitutionValues: {
          'tid': tenantId,
          'mode': settings.mode.apiValue,
          'allowed_ips': settings.allowedIps,
        },
      );
    } catch (e) {
      print('Error updating IP settings for tenant $tenantId: $e');
      throw Exception('Failed to save IP security settings');
    }
  }
}
