// Import your specific pool file

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class ProductTourRepository implements IProductTourRepository {
  // Now we inject your custom PostgresPool
  final PostgresPool _db;
  static const String _defaultKey = 'default';
  ProductTourRepository(this._db);

  /// Check if tour is completed (Returns true/false)
  Future<bool> getTourStatus(String userId) async {
    final results = await _db.queryUser(
      "SELECT completed FROM user_product_tours WHERE user_id = @user_id AND tour_key = @tour_key",
      substitutionValues: {'user_id': userId, 'tour_key': _defaultKey},
    );

    if (results.isEmpty) return false;
    return results.first['completed'] as bool? ?? false;
  }

  /// Mark tour as completed (or not)
  Future<void> setTourStatus(String userId, bool completed) async {
    await _db.queryUser(
      '''
        INSERT INTO user_product_tours (user_id, tour_key, completed, completed_at, updated_at)
        VALUES (@user_id, @tour_key, @completed, NOW(), NOW())
        ON CONFLICT (user_id, tour_key)
        DO UPDATE SET
          completed = @completed,
          completed_at = NOW(),
          updated_at = NOW()
      ''',
      substitutionValues: {
        'user_id': userId,
        'tour_key': _defaultKey,
        'completed': completed,
      },
    );
  }

  /// Delete the tour record (Reset)
  Future<void> deleteTourStatus(String userId) async {
    await _db.queryUser(
      "DELETE FROM user_product_tours WHERE user_id = @user_id AND tour_key = @tour_key",
      substitutionValues: {'user_id': userId, 'tour_key': _defaultKey},
    );
  }
}
