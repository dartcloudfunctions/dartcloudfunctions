import 'dart:async';

import 'package:dartcloudfunctions_core/entities/sandbox_account.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:dartcloudfunctions_core/value_objects/tenant_subscription.dart';
import 'package:dartcloudfunctions_infra/persistence/sand_box_repositiry_impl.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

class SandboxActivationConflict implements Exception {
  final String message;

  const SandboxActivationConflict(this.message);

  @override
  String toString() => message;
}

class SandboxService {
  final LOGGING.Logger _logger = LOGGING.Logger('SandboxService');
  final TenantRepository _tenantRepo;
  final SandboxSeeder _seeder;
  static const Duration _trialDuration = Duration(days: 7);
  static const Duration _purgeGraceDuration = Duration(days: 3);

  SandboxService(this._tenantRepo, this._seeder);

  Future<Map<String, dynamic>> activateSandboxForUser({
    required String tenantId,
    required String uid,
  }) async {
    try {
      _logger.info('Activating sandbox for tenant: $tenantId');

      var tenant = await _tenantRepo.getTenantById(tenantId);
      if (tenant == null) {
        throw Exception('No tenant found for id $tenantId.');
      }

      final currentSubscription = tenant.subscription;
      if (currentSubscription != null &&
          currentSubscription.isActive &&
          currentSubscription.plan != SubscriptionTier.sandbox) {
        final currentPlan = currentSubscription.plan.name;
        _logger.warning(
          'Blocked sandbox activation for paid tenant ${tenant.id} on plan $currentPlan',
        );
        throw SandboxActivationConflict(
          'Sandbox activation is not allowed for tenants with an active '
          '$currentPlan subscription.',
        );
      }

      final now = DateTime.now().toUtc();
      final expiresAt = now.add(_trialDuration);
      final purgeAt = expiresAt.add(_purgeGraceDuration);

      final sandboxAccount = SandboxAccount(
        isSandbox: true,
        lastSeededAt: now,
        trialStartedAt: now,
        trialEndsAt: expiresAt,
        purgeAt: purgeAt,
        reminderDaysSent: const <int>[],
        showSandboxIndicators: true,
        autoReset: SandboxAutoReset(
          enabled: true,
          intervalDays: 7,
          nextReset: expiresAt,
        ),
      );

      final newSubscription = TenantSubscription(
        plan: SubscriptionTier.sandbox,
        status: SubscriptionStatus.active,
        billingCycle: BillingCycle.weekly,
        startDate: now,
      );

      tenant = tenant.copyWith(
        isSandbox: true,
        sandboxAccount: sandboxAccount,
        subscription: newSubscription,
        updatedAt: now,
      );

      await _tenantRepo.updateTenant(tenant.id, tenant.toMap());

      final uniqueSuffix = tenant.id.length > 5
          ? tenant.id.substring(tenant.id.length - 5)
          : tenant.id;
      final orgName = 'sandbox_$uniqueSuffix';

      await _seeder.resetSandboxData(
        tenantId: tenant.id,
        uid: uid,
        organizationName: orgName,
      );

      _logger.info('Sandbox activated successfully for ${tenant.id}');

      return {
        'tenantId': tenant.id,
        'organizationName': orgName,
        'expiresIn': '7 days',
        'purgeGraceDays': _purgeGraceDuration.inDays,
        'expiresAt': expiresAt.toIso8601String(),
        'purgeAt': purgeAt.toIso8601String(),
        'status': 'active',
        'redirect': '/dashboard',
      };
    } catch (e) {
      _logger.severe('Error activating sandbox: $e');
      rethrow;
    }
  }

  Future<void> resetSandbox(String tenantId, String uid) async {
    final tenant = await _tenantRepo.getTenantById(tenantId);

    if (tenant == null) throw Exception('Tenant not found');
    if (!tenant.isSandbox) throw Exception('This is not a sandbox account');

    _logger.info('Resetting sandbox data for tenant: $tenantId');

    final orgName =
        'sandbox_${tenant.id.substring(tenant.id.length > 6 ? tenant.id.length - 6 : 0)}';

    await _seeder.resetSandboxData(
      tenantId: tenantId,
      uid: uid,
      organizationName: orgName,
    );
  }

  Future<void> cleanupExpiredSandboxes() async {}
}
