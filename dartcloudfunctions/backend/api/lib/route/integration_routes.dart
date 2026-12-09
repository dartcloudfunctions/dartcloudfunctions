import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_controller.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_service.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/services/aws_oidc_service.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/azure_provisioning_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

/// Full integration route table with auth protection.
///
/// Azure WIF template download is public-by-token so Azure Portal can load the
/// bootstrap ARM template without a Firebase bearer token.
///
/// All other integration routes (connect, list, disconnect, buckets, AWS OIDC,
/// GCP WIF, Azure WIF register, and Azure WIF verify remain behind the
/// `authenticateFirebaseToken` middleware.
class IntegrationRoutes {
  final IntegrationController controller;
  final PostgresPool pool;
  final AppConfiguration config;

  IntegrationRoutes(this.controller, this.pool, this.config);

  static Future<IntegrationRoutes> create(
    PostgresPool dbPool,
    AppConfiguration config,
  ) async {
    final repository = ProjectIntegrationRepository(dbPool);
    final encryption = CredentialEncryption();
    final client = http.Client();
    final azureTokenService = AzureEntraTokenService(httpClient: client);

    final provisioning = AzureProvisioningService(
      repository: repository,
      azureTokenService: azureTokenService,
      httpClient: client,
    );

    final service = IntegrationService(
      repository: repository,
      encryption: encryption,
      azureProvisioning: provisioning,
      azureTokenService: azureTokenService,
      httpClient: client,
    );

    final awsOidcService = AwsOidcService(
      repository: repository,
      httpClient: client,
    );

    return IntegrationRoutes(
      IntegrationController(service, awsOidcService),
      dbPool,
      config,
    );
  }

  // Auth is already applied by the server-level _conditionalAuthMiddleware
  // in server.dart for all non-public paths. Adding it here would double the
  // Firebase token verification and cause invalid-token errors.
  Router get router {
    final router = Router()
      // ── Azure WIF template (public-by-token, no bearer auth) ──
      ..get(
        '/projects/<projectId>/integrations/azure/wif/template/<token>',
        controller.getAzureWifTemplate,
      )
      ..get(
        '/projects/<projectId>/integrations/azure/resources/template/<token>',
        controller.getAzureResourcesTemplate,
      )
      // ───── Core integration lifecycle ─────
      ..post(
        '/projects/<projectId>/integrations/<provider>',
        controller.integrateProject,
      )
      ..get('/projects/<projectId>/integrations', controller.listIntegrations)
      ..delete(
        '/projects/<projectId>/integrations/<provider>',
        controller.disconnectIntegration,
      )
      // ───── AWS OIDC (WIF) onboarding ─────
      ..get(
        '/projects/<projectId>/integrations/aws/oidc/setup-commands',
        controller.getAwsOidcSetupCommands,
      )
      ..post(
        '/projects/<projectId>/integrations/aws/oidc/verify',
        controller.verifyAwsOidc,
      )
      ..get(
        '/projects/<projectId>/integrations/aws/config',
        controller.getAwsConfig,
      )
      // ───── GCP WIF (Workload Identity) onboarding ─────
      ..post(
        '/projects/<projectId>/integrations/gcp/wif/connect',
        controller.connectGcpWif,
      )
      ..post(
        '/projects/<projectId>/integrations/gcp/wif/verify',
        controller.verifyGcpWif,
      )
      ..post(
        '/projects/<projectId>/integrations/gcp/wif/diagnostics',
        controller.diagnoseGcpWif,
      )
      // ───── AWS bucket ─────
      ..get(
        '/projects/<projectId>/integrations/aws/bucket/check',
        controller.checkAwsBucket,
      )
      ..post(
        '/projects/<projectId>/integrations/aws/bucket/validate',
        controller.validateAwsBucket,
      )
      ..get(
        '/projects/<projectId>/integrations/aws/bucket/config',
        controller.getAwsBucketConfig,
      )
      ..post(
        '/projects/<projectId>/integrations/aws/bucket/config',
        controller.saveAwsBucketConfig,
      )
      ..post(
        '/projects/<projectId>/integrations/aws/bucket/save',
        controller.saveAwsBucketConfig,
      )
      // ───── GCP bucket ─────
      ..get(
        '/projects/<projectId>/integrations/gcp/bucket/check',
        controller.checkGcpBucket,
      )
      ..get(
        '/projects/<projectId>/integrations/gcp/bucket/config',
        controller.getGcpBucketConfig,
      )
      ..post(
        '/projects/<projectId>/integrations/gcp/bucket/config',
        controller.saveGcpBucketConfig,
      )
      // ───── Azure ARM resource verification ─────
      ..get(
        '/projects/<projectId>/integrations/azure/resources/verify',
        controller.verifyAzureResources,
      )
      // ───── Azure WIF onboarding API ─────
      ..post(
        '/projects/<projectId>/integrations/azure/resources/template',
        controller.createAzureResourcesTemplate,
      )
      ..post(
        '/projects/<projectId>/integrations/azure/wif/register',
        controller.registerAzureWif,
      )
      ..post(
        '/projects/<projectId>/integrations/azure/wif/verify',
        controller.verifyAzureWif,
      )
      // ───── Azure container ─────
      ..get(
        '/projects/<projectId>/integrations/azure/bucket/check',
        controller.checkAzureBucket,
      )
      ..get(
        '/projects/<projectId>/integrations/azure/bucket/config',
        controller.getAzureBucketConfig,
      )
      ..post(
        '/projects/<projectId>/integrations/azure/bucket/config',
        controller.saveAzureBucketConfig,
      );

    return router;
  }
}
