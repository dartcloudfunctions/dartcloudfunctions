import 'dart:convert';

import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_infra/persistence/tenant_repository_impl.dart';
import 'package:ds_shelf/ds_shelf.dart';

Middleware tenantMiddleware(TenantRepositoryImpl tenantRepository) {
  return (Handler innerHandler) {
    return (Request request) async {
      final user = request.context['user'] as Map<String, dynamic>?;

      if (user == null || user['uid'] == null) {
        return Response.forbidden(
          jsonEncode({
            'status': 'fail',
            'error': {
              'code': 'USER_NOT_FOUND',
              'message': 'User not found in request context',
            },
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final tenantId = user['tenant_id']?.toString();
      if (tenantId == null || tenantId.isEmpty) {
        return Response.forbidden(
          jsonEncode({
            'status': 'fail',
            'error': {
              'code': 'TENANT_ID_MISSING',
              'message':
                  'Authenticated user is missing a canonical tenant_id link',
            },
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final Tenant? tenant = await tenantRepository.getTenantById(tenantId);
      if (tenant == null) {
        return Response.forbidden(
          jsonEncode({
            'status': 'fail',
            'error': {
              'code': 'TENANT_NOT_FOUND',
              'message': 'Tenant not found for this user',
            },
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      if (tenant.isSandbox && tenant.sandboxAccount?.trialEndsAt != null) {
        final now = DateTime.now().toUtc();
        final sandboxAccount = tenant.sandboxAccount!;
        final trialExpired = sandboxAccount.isTrialExpiredAt(now);
        final purgeDue = sandboxAccount.isPurgeDueAt(now);
        final graceActive = sandboxAccount.isInGracePeriodAt(now);

        if (purgeDue || (trialExpired && !_isGraceExemptPath(request))) {
          return Response.forbidden(
            jsonEncode({
              'status': 'fail',
              'error': {
                'code': purgeDue ? 'SANDBOX_PURGED' : 'SANDBOX_EXPIRED',
                'message': purgeDue
                    ? 'Sandbox grace period has ended and the tenant is scheduled for deletion'
                    : 'Sandbox trial has expired. Upgrade before data is purged.',
                'expiresAt': sandboxAccount.trialEndsAt.toIso8601String(),
                'purgeAt': sandboxAccount.purgeAt?.toIso8601String(),
              },
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        final updatedRequest = request.change(
          context: {
            ...request.context,
            'tenant': tenant,
            'tenantId': tenantId,
            'sandboxExpired': trialExpired,
            'sandboxGraceActive': graceActive,
            'sandboxPurgeAt': sandboxAccount.purgeAt?.toIso8601String(),
          },
        );

        return innerHandler(updatedRequest);
      }

      final updatedRequest = request.change(
        context: {...request.context, 'tenant': tenant, 'tenantId': tenantId},
      );

      return innerHandler(updatedRequest);
    };
  };
}

bool _isGraceExemptPath(Request request) {
  final path = request.requestedUri.path.toLowerCase();
  return path.startsWith('/api/v1/billing/') ||
      path == '/api/v1/billing' ||
      path.startsWith('/api/internal/sandbox/status') ||
      path.startsWith('/api/setting/notification');
}
