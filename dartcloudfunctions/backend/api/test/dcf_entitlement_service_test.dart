import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:test/test.dart';

void main() {
  group('DcfEntitlementService', () {
    test('resolves sandbox baseline limits and disabled deployment access', () {
      final entitlement = DcfEntitlementService.resolve(
        tenantId: 'tenant_1',
        planType: 'sandbox',
      );

      expect(entitlement.enabled, isTrue);
      expect(entitlement.apiAccessEnabled, isTrue);
      expect(entitlement.featureBundleKey, 'sandbox');
      expect(entitlement.limit('limits.global.max_projects', fallback: 0), 1);
      expect(entitlement.limit('limits.project.max_functions', fallback: 0), 1);
      expect(entitlement.allowedProviders, isEmpty);
      expect(
        entitlement.boolean('features.compute.can_deploy', fallback: true),
        isFalse,
      );
    });

    test('resolves paid plans with unlimited project/function limits', () {
      for (final plan in ['standard', 'enhanced', 'enterprise']) {
        final entitlement = DcfEntitlementService.resolve(
          tenantId: 'tenant_1',
          planType: plan,
        );

        expect(entitlement.enabled, isTrue);
        expect(entitlement.featureBundleKey, plan);
        expect(
          entitlement.limit('limits.global.max_projects', fallback: 0),
          -1,
        );
        expect(
          entitlement.limit('limits.project.max_functions', fallback: 0),
          -1,
        );
        expect(
          entitlement.limit(
            'limits.project.max_default_functions',
            fallback: 0,
          ),
          1,
        );
        expect(
          entitlement.boolean('features.compute.can_deploy', fallback: false),
          isTrue,
        );
      }
    });

    test('restricts standard provider access to GCP', () {
      final entitlement = DcfEntitlementService.resolve(
        tenantId: 'tenant_1',
        planType: 'standard',
      );

      expect(entitlement.allowedProviders, ['gcp']);
      expect(entitlement.allowsProvider('gcp'), isTrue);
      expect(entitlement.allowsProvider('aws'), isFalse);
      expect(entitlement.allowsProvider('azure'), isFalse);
    });

    test(
      'allows enhanced and enterprise provider access to GCP, AWS, and Azure',
      () {
        for (final plan in ['enhanced', 'enterprise']) {
          final entitlement = DcfEntitlementService.resolve(
            tenantId: 'tenant_1',
            planType: plan,
          );

          expect(entitlement.allowedProviders, ['gcp', 'aws', 'azure']);
          expect(entitlement.allowsProvider('gcp'), isTrue);
          expect(entitlement.allowsProvider('aws'), isTrue);
          expect(entitlement.allowsProvider('azure'), isTrue);
        }
      },
    );

    test('allows GKE runtime target only for enterprise', () {
      for (final plan in ['standard', 'enhanced']) {
        final entitlement = DcfEntitlementService.resolve(
          tenantId: 'tenant_1',
          planType: plan,
        );

        expect(entitlement.allowsGcpRuntimeTarget('cloud_run'), isTrue);
        expect(entitlement.allowsGcpRuntimeTarget('gke'), isFalse);
      }

      final enterprise = DcfEntitlementService.resolve(
        tenantId: 'tenant_1',
        planType: 'enterprise',
      );

      expect(enterprise.allowsGcpRuntimeTarget('cloud_run'), isTrue);
      expect(enterprise.allowsGcpRuntimeTarget('gke'), isTrue);
    });

    test('returns disabled entitlement for missing or unknown plans', () {
      final entitlement = DcfEntitlementService.resolve(
        tenantId: 'tenant_1',
        planType: 'none',
      );

      expect(entitlement.enabled, isFalse);
      expect(entitlement.apiAccessEnabled, isFalse);
      expect(entitlement.featureBundleKey, 'none');
      expect(entitlement.allowedProviders, isEmpty);
      expect(entitlement.limit('limits.project.max_functions', fallback: 7), 7);
    });
  });
}
