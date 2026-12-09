import 'dart:convert';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:postgres/postgres.dart';

// ─── Abstract interface ────────────────────────────────────────────────────────

abstract class IntegrationRepository {
  Future<Integration> createIntegration(Integration integration);
  Future<List<Integration>> getIntegrationsByProject(String projectId);
  Future<Integration> updateIntegration(Integration integration);
}

// ─── Postgres implementation ───────────────────────────────────────────────────

class ProjectIntegrationRepository implements IntegrationRepository {
  final PostgresPool _dbPool;
  ProjectIntegrationRepository(this._dbPool);

  // ── Create ──────────────────────────────────────────────────────────────────

  @override
  Future<Integration> createIntegration(Integration integration) async {
    final conn = await _dbPool.getAppConnection();
    const query = '''
      INSERT INTO project_integrations (
        project_id, provider, account_identifier, config, status, created_at, updated_at
      )
      VALUES (
        @projectId, @provider, @accountIdentifier, @config::jsonb, @status, NOW(), NOW()
      )
      RETURNING id, created_at, updated_at;
    ''';

    final result = await conn.execute(
      Sql.named(query),
      parameters: {
        'projectId': integration.projectId,
        'provider': integration.provider,
        'accountIdentifier': integration.accountIdentifier,
        'config': integration.config == null
            ? null
            : jsonEncode(integration.config),
        'status': integration.status,
      },
    );

    final row = result.first;
    return integration.copyWith(
      id: row[0] as int,
      createdAt: row[1] as DateTime,
      updatedAt: row[2] as DateTime,
    );
  }

  // ── Read ────────────────────────────────────────────────────────────────────

  @override
  Future<List<Integration>> getIntegrationsByProject(String projectId) async {
    final conn = await _dbPool.getAppConnection();
    const query = '''
      SELECT id, project_id, provider, account_identifier, config, status, created_at, updated_at
      FROM project_integrations
      WHERE project_id = @projectId
      ORDER BY created_at DESC;
    ''';

    final results = await conn.execute(
      Sql.named(query),
      parameters: {'projectId': projectId},
    );

    return results
        .map(
          (row) => Integration(
            id: row[0] as int,
            projectId: row[1] as String,
            provider: row[2] as String,
            accountIdentifier: row[3] as String?,
            // Postgres driver returns jsonb as Map — cast safely
            config: row[4] == null
                ? null
                : Map<String, dynamic>.from(row[4] as Map),
            status: row[5] as String,
            createdAt: row[6] as DateTime,
            updatedAt: row[7] as DateTime,
          ),
        )
        .toList();
  }

  // ── Update ──────────────────────────────────────────────────────────────────

  @override
  Future<Integration> updateIntegration(Integration integration) async {
    final conn = await _dbPool.getAppConnection();
    const query = '''
      UPDATE project_integrations
      SET account_identifier = @accountIdentifier,
          config = @config::jsonb,
          status = @status,
          updated_at = NOW()
      WHERE id = @id
      RETURNING updated_at;
    ''';

    final result = await conn.execute(
      Sql.named(query),
      parameters: {
        'id': integration.id,
        'accountIdentifier': integration.accountIdentifier,
        'config': integration.config == null
            ? null
            : jsonEncode(integration.config),
        'status': integration.status,
      },
    );

    if (result.isEmpty) {
      throw Exception(
        'Integration id "${integration.id}" not found — update failed',
      );
    }

    return integration.copyWith(updatedAt: result.first[0] as DateTime);
  }
}
