import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:openfeature_provider_intellitoggle/openfeature_provider_intellitoggle.dart';

/// Configures and initializes IntelliToggle with OpenFeature.
class FeatureFlagConfig {
  static late final IntelliToggleClient _client;
  static bool _initialized = false;

  final logger = LOGGING.Logger('Feature Flag Initialization');

  /// Initializes the feature flag system. Call once at startup.
  static Future<void> initialize({
    String? environment,
    String? namespace,
    String? apiUrl,
    String? projectId,
    String? clientId,
    String? clientSecret,
    String? tenantId,
  }) async {
    if (_initialized) return;

    final env = environment ?? 'production';
    final ns = namespace ?? 'dartcloudfunctions';
    final baseUri = Uri.parse(apiUrl ?? 'https://api.intellitoggle.com');

    if (clientId == null || clientId.isEmpty) {
      throw Exception('[FeatureFlag] Missing IntelliToggle clientId.');
    }

    if (clientSecret == null || clientSecret.isEmpty) {
      throw Exception('[FeatureFlag] Missing IntelliToggle clientSecret.');
    }

    if (tenantId == null || tenantId.isEmpty) {
      throw Exception('[FeatureFlag] Missing IntelliToggle tenantId.');
    }

    final api = OpenFeatureAPI();
    final provider = IntelliToggleProvider(
      clientId: clientId,
      clientSecret: clientSecret,
      tenantId: tenantId,
      options: IntelliToggleOptions.production(baseUri: baseUri),
    );

    await provider.initialize();
    await api.setProvider(provider);

    final globalContext = <String, Object?>{
      'env': env,
      'environment': env,
      'namespace': ns,
      if (projectId != null && projectId.isNotEmpty) 'projectId': projectId,
    };

    api.setGlobalContext(OpenFeatureEvaluationContext(globalContext));

    final client = FeatureClient(
      metadata: ClientMetadata(name: ns),
      hookManager: HookManager(),
      defaultContext: EvaluationContext(attributes: globalContext),
    );

    _client = IntelliToggleClient(client);

    _initialized = true;
    print(
      '[FeatureFlag] IntelliToggle initialized successfully (env=$env, namespace=$ns)',
    );
  }

  static IntelliToggleClient get client => _client;
}
