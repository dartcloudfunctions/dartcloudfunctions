import 'package:platform_entitlements_core/platform_entitlements_core.dart';

class DcfEntitlementService {
  static const String productKey = 'dartcloudfunctions';
  static const String providerAllowlistKey = 'features.providers.allowed';
  static const String gcpGkeRuntimeKey = 'features.gcp.runtime_targets.gke';
  static const Set<String> supportedProviders = <String>{'gcp', 'aws', 'azure'};

  static final PlatformEntitlementCatalog _catalog = PlatformEntitlementCatalog(
    products: const [
      PlatformProductDefinition(
        productKey: productKey,
        displayName: 'DartCloudFunctions',
        description: 'Dart serverless functions platform',
      ),
    ],
    plans: const [
      PlatformPlanDefinition(
        planCode: 'sandbox',
        displayName: 'DartCloudFunctions Sandbox',
        priority: 10,
        entitlements: [
          PlatformProductEntitlementTemplate(
            productKey: productKey,
            apiAccessEnabled: true,
            featureBundleKey: 'sandbox',
            billingMode: PlatformBillingMode.zeroRated,
            metadata: {
              'limits.global.max_projects': '1',
              'limits.project.max_functions': '1',
              'limits.project.max_default_functions': '1',
              'features.compute.can_deploy': 'false',
              gcpGkeRuntimeKey: 'false',
              providerAllowlistKey: '',
            },
          ),
        ],
      ),
      PlatformPlanDefinition(
        planCode: 'standard',
        displayName: 'DartCloudFunctions Standard',
        priority: 100,
        entitlements: [
          PlatformProductEntitlementTemplate(
            productKey: productKey,
            apiAccessEnabled: true,
            featureBundleKey: 'standard',
            metadata: {
              'limits.global.max_projects': '-1',
              'limits.project.max_functions': '-1',
              'limits.project.max_default_functions': '1',
              'features.compute.can_deploy': 'true',
              gcpGkeRuntimeKey: 'false',
              providerAllowlistKey: 'gcp',
            },
          ),
        ],
      ),
      PlatformPlanDefinition(
        planCode: 'enhanced',
        displayName: 'DartCloudFunctions Enhanced',
        priority: 200,
        entitlements: [
          PlatformProductEntitlementTemplate(
            productKey: productKey,
            apiAccessEnabled: true,
            featureBundleKey: 'enhanced',
            metadata: {
              'limits.global.max_projects': '-1',
              'limits.project.max_functions': '-1',
              'limits.project.max_default_functions': '1',
              'features.compute.can_deploy': 'true',
              gcpGkeRuntimeKey: 'false',
              providerAllowlistKey: 'gcp,aws,azure',
            },
          ),
        ],
      ),
      PlatformPlanDefinition(
        planCode: 'enterprise',
        displayName: 'DartCloudFunctions Enterprise',
        priority: 300,
        entitlements: [
          PlatformProductEntitlementTemplate(
            productKey: productKey,
            apiAccessEnabled: true,
            featureBundleKey: 'enterprise',
            seatLimit: 250,
            metadata: {
              'limits.global.max_projects': '-1',
              'limits.project.max_functions': '-1',
              'limits.project.max_default_functions': '1',
              'features.compute.can_deploy': 'true',
              gcpGkeRuntimeKey: 'true',
              providerAllowlistKey: 'gcp,aws,azure',
            },
          ),
        ],
      ),
    ],
  );

  static DcfPlanEntitlement resolve({
    required String tenantId,
    required String planType,
  }) {
    final normalizedPlan = normalizePlan(planType);
    if (normalizedPlan == 'none') {
      return DcfPlanEntitlement.none(tenantId: tenantId);
    }

    final contract = _catalog.projectContract(
      tenantId: tenantId,
      activePlanCodes: [normalizedPlan],
    );
    final entitlement = contract.entitlementForProduct(productKey);
    if (entitlement == null || !entitlement.enabled) {
      return DcfPlanEntitlement.none(tenantId: tenantId);
    }

    return DcfPlanEntitlement(
      tenantId: tenantId,
      planType: normalizedPlan,
      productKey: entitlement.productKey,
      enabled: entitlement.enabled,
      apiAccessEnabled: entitlement.apiAccessEnabled,
      featureBundleKey: entitlement.featureBundleKey,
      metadata: entitlement.metadata,
    );
  }

  static int defaultLimitForFlag(String flagKey, {required String planType}) {
    final entitlement = resolve(tenantId: 'default', planType: planType);
    return entitlement.limit(flagKey, fallback: 0);
  }

  static bool defaultBooleanForFlag(
    String flagKey, {
    required String planType,
  }) {
    final entitlement = resolve(tenantId: 'default', planType: planType);
    return entitlement.boolean(flagKey, fallback: false);
  }

  static List<String> defaultAllowedProvidersForPlan(String planType) {
    final entitlement = resolve(tenantId: 'default', planType: planType);
    return entitlement.allowedProviders;
  }

  static bool defaultProviderAllowedForPlan(
    String provider, {
    required String planType,
  }) {
    final entitlement = resolve(tenantId: 'default', planType: planType);
    return entitlement.allowsProvider(provider);
  }

  static String normalizePlan(String planType) {
    final normalized = planType.trim().toLowerCase();
    switch (normalized) {
      case 'sandbox':
      case 'standard':
      case 'enhanced':
      case 'enterprise':
        return normalized;
      default:
        return 'none';
    }
  }

  static String normalizeProvider(String provider) {
    final normalized = provider.trim().toLowerCase();
    return supportedProviders.contains(normalized) ? normalized : '';
  }
}

class DcfPlanEntitlement {
  final String tenantId;
  final String planType;
  final String productKey;
  final bool enabled;
  final bool apiAccessEnabled;
  final String featureBundleKey;
  final Map<String, String> metadata;

  const DcfPlanEntitlement({
    required this.tenantId,
    required this.planType,
    required this.productKey,
    required this.enabled,
    required this.apiAccessEnabled,
    required this.featureBundleKey,
    required this.metadata,
  });

  factory DcfPlanEntitlement.none({required String tenantId}) {
    return DcfPlanEntitlement(
      tenantId: tenantId,
      planType: 'none',
      productKey: DcfEntitlementService.productKey,
      enabled: false,
      apiAccessEnabled: false,
      featureBundleKey: 'none',
      metadata: const <String, String>{},
    );
  }

  int limit(String flagKey, {required int fallback}) {
    final rawValue = metadata[flagKey]?.trim();
    if (rawValue == null || rawValue.isEmpty) {
      return fallback;
    }
    return int.tryParse(rawValue) ?? fallback;
  }

  bool boolean(String flagKey, {required bool fallback}) {
    final rawValue = metadata[flagKey]?.trim().toLowerCase();
    if (rawValue == null || rawValue.isEmpty) {
      return fallback;
    }
    return rawValue == 'true' || rawValue == '1' || rawValue == 'yes';
  }

  List<String> get allowedProviders {
    final rawValue =
        metadata[DcfEntitlementService.providerAllowlistKey]?.trim() ?? '';
    if (rawValue.isEmpty) {
      return const <String>[];
    }

    final seen = <String>{};
    final providers = <String>[];
    for (final entry in rawValue.split(',')) {
      final provider = DcfEntitlementService.normalizeProvider(entry);
      if (provider.isNotEmpty && seen.add(provider)) {
        providers.add(provider);
      }
    }
    return providers;
  }

  bool allowsProvider(String provider) {
    final normalized = DcfEntitlementService.normalizeProvider(provider);
    return normalized.isNotEmpty && allowedProviders.contains(normalized);
  }

  bool allowsGcpRuntimeTarget(String runtimeTarget) {
    final normalized = runtimeTarget.trim().toLowerCase().replaceAll('-', '_');
    if (normalized == 'cloud_run' || normalized == 'cloudrun') return true;
    if (normalized == 'gke') {
      return boolean(DcfEntitlementService.gcpGkeRuntimeKey, fallback: false);
    }
    return false;
  }

  Map<String, dynamic> toJson() {
    return {
      'tenantId': tenantId,
      'planType': planType,
      'productKey': productKey,
      'enabled': enabled,
      'apiAccessEnabled': apiAccessEnabled,
      'featureBundleKey': featureBundleKey,
      'allowedProviders': allowedProviders,
      'metadata': metadata,
    };
  }
}
