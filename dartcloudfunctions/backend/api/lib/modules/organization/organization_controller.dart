import 'dart:convert';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/shared/tenant_summary_serializer.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:postgres/postgres.dart';

class OrganizationController {
  final PostgresPool pool;

  OrganizationController(this.pool);

  // Backward-compatible endpoint that now returns tenant information.
  Future<Response> getMyOrganization(Request request) async {
    try {
      final user = request.context['user'] as Map<String, dynamic>?;
      if (user == null || user['uid'] == null) {
        return Response.forbidden(
          jsonEncode({'error': 'Unauthorized'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final uid = user['uid'].toString();
      final userConn = await pool.getUserConnection();

      final hasTenantIdColumn = await _usersHasTenantIdColumn(userConn);
      final userRs = await userConn.execute(
        Sql.named(
          hasTenantIdColumn
              ? '''
                SELECT COALESCE(tenant_id, organization_id) AS tenant_id
                FROM users
                WHERE uid = @uid
                LIMIT 1
              '''
              : '''
                SELECT organization_id AS tenant_id
                FROM users
                WHERE uid = @uid
                LIMIT 1
              ''',
        ),
        parameters: {'uid': uid},
      );

      if (userRs.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'User not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final tenantId = userRs.first.toColumnMap()['tenant_id']?.toString();
      if (tenantId == null || tenantId.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Tenant not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final appConn = await pool.getAppConnection();
      final tenantRs = await appConn.execute(
        Sql.named('''
          SELECT id, name, owner_id, created_at, updated_at
          FROM tenants
          WHERE id = @tenantId
          LIMIT 1
        '''),
        parameters: {'tenantId': tenantId},
      );

      if (tenantRs.isEmpty) {
        return Response.notFound(
          jsonEncode({'error': 'Tenant not found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final tenant = serializeTenantSummary(
        tenantRs.first.toColumnMap().cast<String, dynamic>(),
      );
      return Response.ok(
        jsonEncode({'tenant': tenant, 'organization': tenant}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      print('getMyOrganization error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to load tenant'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  Future<bool> _usersHasTenantIdColumn(Connection conn) async {
    final rs = await conn.execute(
      Sql.named('''
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'users'
          AND column_name = 'tenant_id'
        LIMIT 1
      '''),
    );
    return rs.isNotEmpty;
  }
}
