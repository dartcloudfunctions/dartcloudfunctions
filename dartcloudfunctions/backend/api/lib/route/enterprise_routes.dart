import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/control_plane_enterprise_lead_client.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_submission_key_value_controller.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_form_controller.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_service_form.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart'; // 👈 Added

class EnterpriseFormRoutes {
  final EnterpriseController enterpriseController;
  final EnterpriseFormKeyController enterpriseFormKeyController;

  EnterpriseFormRoutes(
    this.enterpriseController,
    this.enterpriseFormKeyController,
  );

  // 1. Accept Shared Dependencies
  static Future<EnterpriseFormRoutes> create(
    PostgresPool pool,
    AppConfiguration config,
  ) async {
    final enterpriseEmailService = BrevoEmailService(
      apiKey: config.enterpriseSubmissionApiKey,
    );
    final enterpriseService = EnterpriseService.create(
      pool,
      emailService: enterpriseEmailService,
      recipientEmail: config.enterpriseSubmissionRecipient,
      controlPlaneClient: ControlPlaneEnterpriseLeadClient(
        apiBaseUrl: config.controlPlaneApiBaseUrl,
        productLeadApiKey: config.controlPlaneProductLeadApiKey,
      ),
    );
    final enterpriseController = EnterpriseController(enterpriseService);

    final enterpriseFormKeyController = EnterpriseFormKeyController(config);

    return EnterpriseFormRoutes(
      enterpriseController,
      enterpriseFormKeyController,
    );
  }

  Router get router {
    final router = Router();

    // ✅ Public endpoints (No Auth Middleware added)
    router.post(
      '/enterprise-signup',
      enterpriseController.createEnterpriseLead,
    );
    router.get('/form-key', enterpriseFormKeyController.getEnterpriseFormValue);

    return router;
  }
}
