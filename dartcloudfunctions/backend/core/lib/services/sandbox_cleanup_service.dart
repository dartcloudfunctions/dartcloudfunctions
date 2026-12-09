import 'dart:async';

import 'package:dartcloudfunctions_core/services/firebase_admin_helper.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';

class SandboxCleanupService {
  final LOGGING.Logger _logger = LOGGING.Logger('SandboxCleanupService');
  final TenantRepository _tenantRepo;
  final NotificationService? _notificationService;
  Timer? _timer;

  SandboxCleanupService(
    this._tenantRepo, {
    NotificationService? notificationService,
  }) : _notificationService = notificationService;

  void start({Duration interval = const Duration(hours: 12)}) {
    _logger.info(
      'Starting Sandbox Cleanup Service (every ${interval.inHours}h)',
    );
    unawaited(_runLifecycleCycle());
    _timer = Timer.periodic(interval, (_) => unawaited(_runLifecycleCycle()));
  }

  void stop() {
    _timer?.cancel();
    _logger.info('Sandbox Cleanup Service stopped');
  }

  Future<void> _runLifecycleCycle() async {
    try {
      await _sendExpiryReminders();
      await _runCleanup();
    } catch (e, stackTrace) {
      _logger.severe('Sandbox lifecycle cycle failed: $e', e, stackTrace);
    }
  }

  Future<void> _sendExpiryReminders() async {
    final notificationService = _notificationService;
    if (notificationService == null) {
      return;
    }

    final now = DateTime.now().toUtc();
    final tenants = await _tenantRepo.listTenants();

    for (final tenant in tenants) {
      final sandboxAccount = tenant.sandboxAccount;
      if (!tenant.isSandbox || sandboxAccount == null) {
        continue;
      }

      if (sandboxAccount.isTrialExpiredAt(now)) {
        continue;
      }

      final reminderDay = _resolveReminderDay(
        trialEndsAt: sandboxAccount.trialEndsAt,
        now: now,
      );
      if (reminderDay == null ||
          sandboxAccount.reminderDaysSent.contains(reminderDay)) {
        continue;
      }

      final userUids = await _tenantRepo.getUserUidsByTenant(tenant.id);
      if (userUids.isEmpty) {
        continue;
      }

      final title =
          'Sandbox expires in $reminderDay day${reminderDay == 1 ? '' : 's'}';
      final message =
          'Your sandbox tenant will expire on '
          '${sandboxAccount.trialEndsAt.toIso8601String()}. '
          'Upgrade before '
          '${sandboxAccount.purgeAt?.toIso8601String() ?? sandboxAccount.trialEndsAt.toIso8601String()} '
          'to keep your tenant and data.';

      for (final uid in userUids) {
        await notificationService.sendNotification(
          tenantId: tenant.id,
          userId: uid,
          type: NotifType.sandboxExpiry,
          title: title,
          message: message,
          data: {
            'days_remaining': reminderDay,
            'trial_ends_at': sandboxAccount.trialEndsAt.toIso8601String(),
            'purge_at': sandboxAccount.purgeAt?.toIso8601String() ?? '',
            'tenant_id': tenant.id,
          },
        );
      }

      final nextReminderDays = <int>{
        ...sandboxAccount.reminderDaysSent,
        reminderDay,
      }.toList()..sort((a, b) => b.compareTo(a));

      await _tenantRepo.updateTenant(tenant.id, {
        'sandbox_account': sandboxAccount
            .copyWith(reminderDaysSent: nextReminderDays)
            .toJson(),
      });
    }
  }

  Future<void> _runCleanup() async {
    _logger.info('Checking for purge-ready sandbox accounts...');
    final expiredTenantIds = await _tenantRepo.findExpiredSandboxTenantIds();

    if (expiredTenantIds.isEmpty) {
      _logger.info('No purge-ready sandboxes found.');
      return;
    }

    _logger.info(
      'Found ${expiredTenantIds.length} purge-ready sandbox tenant(s).',
    );
    for (final tenantId in expiredTenantIds) {
      await _cleanupTenant(tenantId);
    }
  }

  Future<void> _cleanupTenant(String tenantId) async {
    try {
      _logger.info('Cleaning up sandbox tenant: $tenantId');

      final userUids = await _tenantRepo.getUserUidsByTenant(tenantId);
      await _tenantRepo.deleteTenantAndUsers(tenantId);

      final auth = FirebaseApp.instance.getAuth();
      final helper = FirebaseAdminHelper(auth);

      var firebaseDeletedCount = 0;
      for (final uid in userUids) {
        try {
          await helper.deleteUserByUid(uid);
          firebaseDeletedCount++;
        } catch (e) {
          _logger.warning('Failed to delete Firebase user $uid: $e');
        }
      }

      _logger.info(
        'Cleanup finished for $tenantId '
        '(${firebaseDeletedCount}/${userUids.length} Firebase users removed)',
      );
    } catch (e, stackTrace) {
      _logger.severe('Failed to cleanup tenant $tenantId: $e', e, stackTrace);
    }
  }

  Future<int> forceCleanup() async {
    _logger.info('Manual force cleanup requested');
    await _runLifecycleCycle();
    return 1;
  }
}

int? _resolveReminderDay({
  required DateTime trialEndsAt,
  required DateTime now,
}) {
  final diff = trialEndsAt.difference(now);
  if (diff.isNegative || diff.inHours <= 0) {
    return null;
  }

  final hoursRemaining = diff.inHours;
  if (hoursRemaining > 72) {
    return null;
  }
  if (hoursRemaining > 48) {
    return 3;
  }
  if (hoursRemaining > 24) {
    return 2;
  }
  return 1;
}
