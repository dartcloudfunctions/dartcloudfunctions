// lib/modules/sandbox/sandbox_controller.dart
import 'dart:convert';
import 'package:dartcloudfunctions_core/services/sandbox_cleanup_service.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:postgres/postgres.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'sandbox_service.dart';

class SandboxController {
  final SandboxService _service;
  final SandboxCleanupService _cleanup;
  final TenantRepository _tenantRepo;
  final PostgresPool _pool;

  SandboxController(this._service, this._cleanup, this._tenantRepo, this._pool);

  /// POST /sandbox/subscribe
  /// Activate sandbox mode for the user's existing tenant
  Future<Response> createSubscription(Request req) async {
    try {
      final user = req.context['user'] as Map<String, dynamic>?;
      if (user == null) return Response.forbidden('Auth required');

      final uid = user['uid'];
      final tenantId = user['tenant_id']?.toString();
      if (tenantId == null || tenantId.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'No canonical tenant_id found'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final result = await _service.activateSandboxForUser(
        tenantId: tenantId,
        uid: uid,
      );

      return Response.ok(
        jsonEncode({'success': true, 'data': result}),
        headers: {'Content-Type': 'application/json'},
      );
    } on SandboxActivationConflict catch (e) {
      return Response(
        409,
        body: jsonEncode({
          'error': 'sandbox_activation_blocked',
          'message': e.toString(),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// POST /sandbox/reset
  /// Delete all projects/functions and re-seed demo data
  Future<Response> resetData(Request req) async {
    try {
      final user = req.context['user'] as Map<String, dynamic>;
      final tenantId = user['tenant_id'];
      final uid = user['uid'];

      if (tenantId == null) return Response.badRequest(body: 'No tenant');

      await _service.resetSandbox(tenantId, uid);

      return Response.ok(
        jsonEncode({'success': true, 'message': 'Reset complete'}),
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  /// GET /sandbox/status
  /// Get current sandbox status including expiration info
  Future<Response> getSandboxStatus(Request req) async {
    try {
      final user = req.context['user'] as Map<String, dynamic>?;
      if (user == null) {
        return Response.forbidden(
          jsonEncode({'error': 'Authentication required'}),
        );
      }

      final tenantId = user['tenant_id'];
      if (tenantId == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'No tenant found'}),
        );
      }

      final tenant = await _tenantRepo.getTenantById(tenantId);

      if (tenant == null) {
        return Response.notFound(jsonEncode({'error': 'Tenant not found'}));
      }

      if (!tenant.isSandbox) {
        return Response.ok(
          jsonEncode({
            'success': true,
            'data': {
              'isSandbox': false,
              'plan':
                  tenant.subscription?.plan.toString().split('.').last ??
                  'unknown',
            },
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final now = DateTime.now().toUtc();
      final expiresAt = tenant.sandboxAccount?.trialEndsAt ?? now;
      final purgeAt = tenant.sandboxAccount?.purgeAt;
      final rawTrialDuration = expiresAt.difference(now);
      final rawPurgeDuration = purgeAt?.difference(now);
      final daysRemaining = rawTrialDuration.isNegative
          ? 0
          : rawTrialDuration.inDays;
      final hoursRemaining = rawTrialDuration.isNegative
          ? 0
          : rawTrialDuration.inHours % 24;
      final isExpired = !expiresAt.isAfter(now);
      final isInGracePeriod =
          isExpired && purgeAt != null && purgeAt.isAfter(now);
      final isExpiringSoon = daysRemaining <= 3 && !isExpired;
      final graceDaysRemaining =
          rawPurgeDuration == null || rawPurgeDuration.isNegative
          ? 0
          : rawPurgeDuration.inDays;

      return Response.ok(
        jsonEncode({
          'success': true,
          'data': {
            'isSandbox': true,
            'isExpired': isExpired,
            'isInGracePeriod': isInGracePeriod,
            'isExpiringSoon': isExpiringSoon,
            'daysRemaining': daysRemaining,
            'hoursRemaining': hoursRemaining,
            'expiresAt': expiresAt.toIso8601String(),
            'purgeAt': purgeAt?.toIso8601String(),
            'graceDaysRemaining': graceDaysRemaining,
            'trialStartedAt': tenant.sandboxAccount?.trialStartedAt
                .toIso8601String(),
            'lastSeededAt': tenant.sandboxAccount?.lastSeededAt
                .toIso8601String(),
            'canUpgrade': purgeAt == null || purgeAt.isAfter(now),
            'reminderDaysSent':
                tenant.sandboxAccount?.reminderDaysSent ?? const <int>[],
            'limits': {'maxProjects': 1, 'maxFunctionsPerProject': 1},
            'autoReset': {
              'enabled': tenant.sandboxAccount?.autoReset?.enabled ?? false,
              'intervalDays':
                  tenant.sandboxAccount?.autoReset?.intervalDays ?? 7,
              'nextReset': tenant.sandboxAccount?.autoReset?.nextReset
                  .toIso8601String(),
            },
          },
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      print('❌ getSandboxStatus error: $e\n$stackTrace');
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// POST /sandbox/cleanup/force (Admin only)
  /// Manually trigger cleanup service
  Future<Response> forceCleanup(Request req) async {
    try {
      await _cleanup.forceCleanup();
      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Cleanup triggered - check logs for results',
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
      );
    }
  }

  // ========== TESTING & DEBUG ENDPOINTS ==========

  /// GET /sandbox/cleanup/status (Admin only)
  /// Check which sandboxes are expired and ready for cleanup
  Future<Response> checkCleanupStatus(Request req) async {
    try {
      final conn = await _pool.getAppConnection();

      final allSandboxes = await conn.execute(
        Sql.named("""
          SELECT 
            id,
            name,
            owner_id,
            created_at,
            (sandbox_account->>'trialStartedAt')::timestamp as trial_started,
            (sandbox_account->>'trialEndsAt')::timestamp as trial_ends,
            CASE 
              WHEN (sandbox_account->>'trialEndsAt')::timestamp < NOW() 
              THEN true 
              ELSE false 
            END as is_expired,
            NOW() - (sandbox_account->>'trialEndsAt')::timestamp as expired_for
          FROM tenants 
          WHERE is_sandbox = true
          ORDER BY trial_ends ASC
        """),
      );

      final sandboxes = allSandboxes.map((row) {
        final map = row.toColumnMap();
        return {
          'tenant_id': map['id'],
          'name': map['name'],
          'owner_id': map['owner_id'],
          'created_at': (map['created_at'] as DateTime).toIso8601String(),
          'trial_started': (map['trial_started'] as DateTime).toIso8601String(),
          'trial_ends': (map['trial_ends'] as DateTime).toIso8601String(),
          'is_expired': map['is_expired'],
          'expired_for': map['expired_for']?.toString() ?? 'Not expired',
        };
      }).toList();

      final expiredCount = sandboxes
          .where((s) => s['is_expired'] == true)
          .length;

      return Response.ok(
        jsonEncode({
          'success': true,
          'data': {
            'total_sandboxes': sandboxes.length,
            'expired_count': expiredCount,
            'active_count': sandboxes.length - expiredCount,
            'sandboxes': sandboxes,
          },
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      print('❌ checkCleanupStatus error: $e\n$stackTrace');
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// POST /sandbox/cleanup/test-expire/:tenantId (Admin only)
  /// Manually expire a sandbox for testing (sets trialEndsAt to 1 hour ago)
  Future<Response> testExpireSandbox(Request req, String tenantId) async {
    try {
      final tenant = await _tenantRepo.getTenantById(tenantId);

      if (tenant == null) {
        return Response.notFound(jsonEncode({'error': 'Tenant not found'}));
      }

      if (!tenant.isSandbox) {
        return Response.badRequest(
          body: jsonEncode({'error': 'This is not a sandbox account'}),
        );
      }

      // Update the trialEndsAt to 1 hour ago
      final expiredDate = DateTime.now().subtract(const Duration(hours: 1));

      final updatedSandboxAccount = tenant.sandboxAccount!.copyWith(
        trialEndsAt: expiredDate,
      );

      await _tenantRepo.updateTenant(tenantId, {
        'sandbox_account': updatedSandboxAccount.toJson(),
      });

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Sandbox manually expired for testing',
          'tenant_id': tenantId,
          'old_trial_ends_at': tenant.sandboxAccount!.trialEndsAt
              .toIso8601String(),
          'new_trial_ends_at': expiredDate.toIso8601String(),
          'note': 'Run POST /sandbox/cleanup/force to trigger cleanup',
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      print('❌ testExpireSandbox error: $e\n$stackTrace');
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  /// POST /sandbox/cleanup/dry-run (Admin only)
  /// See what would be deleted without actually deleting
  Future<Response> dryRunCleanup(Request req) async {
    try {
      final expiredTenantIds = await _tenantRepo.findExpiredSandboxTenantIds();

      if (expiredTenantIds.isEmpty) {
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'No expired sandboxes found',
            'tenants_to_delete': [],
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final details = [];

      for (final tenantId in expiredTenantIds) {
        final tenant = await _tenantRepo.getTenantById(tenantId);
        final userUids = await _tenantRepo.getUserUidsByTenant(tenantId);

        details.add({
          'tenant_id': tenantId,
          'tenant_name': tenant?.name ?? 'Unknown',
          'owner_id': tenant?.ownerId ?? 'Unknown',
          'trial_ends_at': tenant?.sandboxAccount?.trialEndsAt
              .toIso8601String(),
          'users_to_delete': userUids,
          'user_count': userUids.length,
        });
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Dry run complete - no data deleted',
          'expired_count': expiredTenantIds.length,
          'tenants_to_delete': details,
          'next_steps': [
            'Review the tenants_to_delete list',
            'Run POST /sandbox/cleanup/force to actually delete them',
          ],
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, stackTrace) {
      print('❌ dryRunCleanup error: $e\n$stackTrace');
      return Response.internalServerError(
        body: jsonEncode({'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
