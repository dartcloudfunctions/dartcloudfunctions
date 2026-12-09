import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/pricing_tier.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:postgres/postgres.dart';



class PricingRepository implements PricingTireRepository {
  final PostgresPool pool;

  PricingRepository(this.pool);

  @override
  Future<List<PricingTierModel>> getAllTiers() async {
    final conn = await pool.getAppConnection();
    final rs = await conn.execute(Sql.named("SELECT * FROM pricing_tiers"));
    return rs.map((row) => PricingTierModel.fromJson(row.toColumnMap())).toList();
  }
}
