import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:postgres/postgres.dart';

class AdminUserRepository {
  final PostgresPool _pool;
  AdminUserRepository(this._pool);

  Future<List<Map<String, dynamic>>> getAllUsers() async {
    final conn = await _pool.getUserConnection();
    final rs = await conn.execute(
      Sql.named("""
      SELECT id, uid, email, display_name, role, is_active, created_at, last_sign_in_at
      FROM users
      ORDER BY created_at DESC
    """),
    );
    return rs.map((row) => row.toColumnMap()).toList();
  }

  Future<void> updateUserRole(String uid, String role) async {
    final conn = await _pool.getUserConnection();
    await conn.execute(
      Sql.named("""
      UPDATE users SET role = @role, updated_at = NOW() WHERE uid = @uid
    """),
      parameters: {'role': role, 'uid': uid},
    );
  }

  Future<Map<String, dynamic>?> getUserSettings(String uid) async {
    final conn = await _pool.getUserConnection();
    final rs = await conn.execute(
      Sql.named("""
      SELECT display_name, email, phone, photo_url, timezone, language, preferences, metadata
      FROM users WHERE uid = @uid
    """),
      parameters: {'uid': uid},
    );
    return rs.isEmpty ? null : rs.first.toColumnMap();
  }

  Future<void> updateGeneralSettings(
    String uid,
    Map<String, dynamic> updates,
  ) async {
    final conn = await _pool.getUserConnection();

    final setClauses = <String>[];
    final params = <String, dynamic>{'uid': uid};

    updates.forEach((k, v) {
      setClauses.add('$k = @$k');
      params[k] = v;
    });

    setClauses.add('updated_at = NOW()');

    await conn.execute(
      Sql.named("""
      UPDATE users SET ${setClauses.join(', ')} WHERE uid = @uid
    """),
      parameters: params,
    );
  }

  Future<void> updatePassword(String uid, String hash) async {
    final conn = await _pool.getUserConnection();
    await conn.execute(
      Sql.named("""
      UPDATE users SET password = @pwd, updated_at = NOW() WHERE uid = @uid
    """),
      parameters: {'pwd': hash, 'uid': uid},
    );
  }

  Future<Map<String, dynamic>> createInvitation({
    required String email,
    required String role,
    required String invitedBy,
    required String tenantId,
    required DateTime expiresAt,
    required String token,
  }) async {
    final conn = await _pool.getUserConnection();
    final rs = await conn.execute(
      Sql.named("""
      INSERT INTO user_invitations
      (id, email, token, role, invited_by, tenant_id, expires_at, status, created_at)
      VALUES (@id, @em, @tok, @role, @by, @tid, @exp, 'pending', NOW())
      RETURNING *;
    """),
      parameters: {
        'id': token,
        'em': email,
        'tok': token,
        'role': role,
        'by': invitedBy,
        'tid': tenantId,
        'exp': expiresAt,
      },
    );

    return rs.first.toColumnMap();
  }
}
