import 'package:dartcloudfunctions_core/entities/ip_security_model.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:ds_shelf/ds_shelf.dart';

Middleware checkIpRestrictions(IpSecurityRepository repository) {
  return (Handler innerHandler) {
    return (Request request) async {
      // 1. Skip IP check for health checks or specific public paths
      if (request.url.path == 'health') {
        return innerHandler(request);
      }

      // 2. Get Tenant ID from Context (Populated by Auth Middleware)
      // Since IP restrictions are now per-tenant, we need to know who the tenant is.
      final userContext = request.context['user'] as Map<String, dynamic>?;
      final tenantId = userContext?['tenant_id'] as String?;

      // If there is no tenant (e.g., unauthenticated public route), we skip the check.
      // If you want to block unknown users, change this to return Response.forbidden.
      if (tenantId == null || tenantId.isEmpty) {
        return innerHandler(request);
      }

      // 3. Fetch Settings for THIS Tenant
      final settings = await repository.getSettings(tenantId);

      // 4. If "Allow All", proceed immediately
      if (settings.mode == IpMode.allowAll) {
        return innerHandler(request);
      }

      // 5. Get User IP
      // X-Forwarded-For is standard for apps behind load balancers (Firebase/Cloud Run)
      final forwardedFor = request.headers['x-forwarded-for'];
      String userIp = 'unknown';

      if (forwardedFor != null) {
        // The header can contain multiple IPs "client, proxy1, proxy2". We want the first one.
        userIp = forwardedFor.split(',').first.trim();
      } else {
        // Fallback for local testing
        userIp =
            request.context['shelf.io.connection_info']?.toString() ??
            'unknown';
      }

      // 6. Check List
      // Note: This matches exact strings. If you need CIDR (e.g. 192.168.1.0/24),
      // you will need a helper function here.
      if (settings.allowedIps.contains(userIp)) {
        return innerHandler(request);
      }

      // 7. Block
      print('â›” Tenant $tenantId Blocked IP: $userIp');
      return Response.forbidden(
        'Access Denied: Your IP ($userIp) is not allowed for this tenant.',
      );
    };
  };
}
