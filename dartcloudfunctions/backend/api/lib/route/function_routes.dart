import 'package:dartcloudfunctions_api/modules/file_upload/file_upload_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_controller.dart';
import 'package:dartcloudfunctions_api/modules/function/create_functions/create_function_service.dart';
import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_api/modules/function/trigger_type_controller.dart';
import 'package:dartcloudfunctions_core/entities/credential_encryption.dart';
import 'package:dartcloudfunctions_core/services/azure_entra_token_service.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/gcp_storage_service.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';
import 'package:dartcloudfunctions_infra/persistence/dart_runtime_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/function_create_repository_impl.dart';
import 'package:dartcloudfunctions_infra/persistence/notification_repository.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

class FunctionRoutes {
  final FunctionController _controller;
  final TriggerTypeController _triggerController;
  final PostgresPool pool;
  final AppConfiguration config;

  FunctionRoutes(
    this._controller,
    this._triggerController,
    this.pool,
    this.config,
  );

  static FunctionRoutes create(PostgresPool pool, AppConfiguration config) {
    // ✅ STEP 1: Create shared encryption instance
    final encryption = CredentialEncryption();

    // Validate encryption is working
    if (!CredentialEncryption.validateSetup()) {
      throw Exception('❌ Credential encryption validation failed!');
    }
    print('✅ Credential encryption validated successfully');

    // ✅ STEP 2: Create Notification Service
    final notifRepo = PostgresNotificationRepository(pool);
    final notificationService = NotificationService(
      notifRepo,
      projectId: config.firebaseProjectId,
      serviceAccountEmail: config.workloadIdentityServiceAccountEmail,
      emailService: BrevoEmailService(
        apiKey: config.enterpriseSubmissionApiKey,
      ),
    );

    // ✅ STEP 3: Create Integration Service with encryption
    final integrationRepo = ProjectIntegrationRepository(pool);
    final httpClient = http.Client();
    final azureTokenService = AzureEntraTokenService(httpClient: httpClient);

    // ✅ STEP 5: Create Function Service
    final functionRepository = FunctionRepositoryImpl(pool);
    final runtimeRepository = DartRuntimeRepositoryImpl(pool);
    final runtimeService = RuntimeVersionService(runtimeRepository);
    final functionService = FunctionService(functionRepository, runtimeService);

    // ✅ STEP 6: Create Other Services
    final gcpStorageService = GCPStorageService();
    final fileUploadService = FileUploadService(
      gcpStorageService,
      integrationRepo,
      encryption,
      azureTokenService,
      httpClient: httpClient,
    );
    const triggerController = TriggerTypeController();

    // ✅ STEP 7: Create Controller
    final controller = FunctionController(
      functionService,
      fileUploadService,
      pool,
      notificationService,
    );

    return FunctionRoutes(controller, triggerController, pool, config);
  }

  Router get router {
    final router = Router();

    // ==========================================
    // 🌐 PUBLIC WEBHOOKS
    // ==========================================
    final webhookRouter = Router()
      ..post('/create-docker', _controller.legacyDeploymentLifecycleRetired)
      ..post('/create-deployment', _controller.legacyDeploymentLifecycleRetired)
      ..post('/function-logs', _controller.legacyDeploymentLifecycleRetired);

    router.mount('/webhooks', webhookRouter);

    // ==========================================
    // 🔒 PROTECTED ROUTES
    // ==========================================
    final protected = Pipeline()
        .addMiddleware(authenticateFirebaseToken(pool, config))
        .addHandler(
          Router()
            // ---------------------------------------------------------
            // 🚨 IMPORTANT: STATIC ROUTES MUST BE DEFINED FIRST 🚨
            // ---------------------------------------------------------
            // ✅ Fixed: Specific routes moved to the top
            ..get('/trigger-types', _triggerController.getAll)
            ..get('/summary', _controller.getFunctionStatusSummary)
            ..get('/list-by-status', _controller.getFunctionsByDeploymentStatus)
            ..get('/tenant/all', _controller.listFunctionsByTenant)
            ..get('/usage', _controller.getFunctionUsage) // ✅ Usage stats
            // ---------------------------------------------------------
            // ✅ DEPLOYMENT ROUTE (NEW!)
            // ---------------------------------------------------------
            ..post(
              '/<fnId>/deploy',
              _controller.legacyDeploymentLifecycleRetired,
            )
            ..patch('/<fnId>/set-default', _controller.setDefaultFunction)
            ..delete('/<fnId>', _controller.deleteFunction)
            // ---------------------------------------------------------
            // 🔽 DYNAMIC ROUTES (Wildcards) GO AFTER
            // ---------------------------------------------------------
            // CRUD
            ..post('/', _controller.createFunction)
            ..post('/save', _controller.saveFunction)
            ..put('/update', _controller.updateFunction)
            // Dynamic Routes (/<projectId> captures everything if placed at top)
            ..post('/status/update', _controller.updateFunctionStatus)
            ..get('/<projectId>/defaults', _controller.listDefaultFunctions)
            ..get('/<projectId>/deployed', _controller.listDeployedFunctions)
            ..get('/<projectId>/non-draft', _controller.listNonDraftFunctions)
            ..get('/<projectId>/summary', _controller.getFunctionsSummary)
            ..get('/<projectId>', _controller.listFunctions)
            // File Uploads
            ..post('/upload/code', _controller.uploadCodeFile)
            ..post('/upload/docker', _controller.uploadDockerFile)
            ..post('/upload/yaml', _controller.uploadYamlFile)
            ..post('/upload/multiple', _controller.uploadMultipleFiles)
            ..post('/get-file', _controller.getFile),
        );

    router.mount('/', protected);

    return router;
  }
}
