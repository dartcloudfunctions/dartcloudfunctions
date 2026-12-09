import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/control_plane_enterprise_lead_client.dart';
import 'package:dartcloudfunctions_core/entities/enterpise_form.dart';
import 'package:dartcloudfunctions_core/services/brevo_email_service.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:postgres/postgres.dart';

abstract class EnterpriseLeadService {
  Future<EnterpriseLead> createEnterpriseLead(
    EnterpriseLeadSubmission submission,
  );
}

class EnterpriseService implements EnterpriseLeadService {
  final PostgresPool _pool;
  final BrevoEmailService _emailService;
  final String _recipientEmail;
  final ControlPlaneEnterpriseLeadClient? _controlPlaneClient;

  EnterpriseService._(
    this._pool,
    this._emailService,
    this._recipientEmail,
    this._controlPlaneClient,
  );

  static EnterpriseService create(
    PostgresPool pool, {
    required BrevoEmailService emailService,
    required String recipientEmail,
    ControlPlaneEnterpriseLeadClient? controlPlaneClient,
  }) {
    return EnterpriseService._(
      pool,
      emailService,
      recipientEmail,
      controlPlaneClient,
    );
  }

  @override
  Future<EnterpriseLead> createEnterpriseLead(
    EnterpriseLeadSubmission submission,
  ) async {
    final conn = await _pool.getAppConnection();
    final id = generateSafeUniqueId();

    try {
      final result = await conn.execute(
        Sql.named('''
      INSERT INTO public.enterprise_leads
        (
          id,
          first_name,
          last_name,
          full_name,
          email,
          phone,
          organization,
          company_size,
          industry,
          use_case,
          timeline,
          message
        )
      VALUES
        (
          @id,
          @first_name,
          @last_name,
          @full_name,
          @email,
          @phone,
          @organization,
          @company_size,
          @industry,
          @use_case,
          @timeline,
          @message
        )
      RETURNING
        id,
        first_name,
        last_name,
        full_name,
        email,
        phone,
        organization,
        company_size,
        industry,
        use_case,
        timeline,
        message,
        created_at
    '''),
        parameters: {
          'id': id,
          'first_name': submission.firstName,
          'last_name': submission.lastName,
          'full_name': submission.fullName,
          'email': submission.email,
          'phone': submission.phone,
          'organization': submission.organization,
          'company_size': submission.companySize,
          'industry': submission.industry,
          'use_case': submission.useCase,
          'timeline': submission.timeline,
          'message': submission.message,
        },
      );

      final lead = EnterpriseLead.fromMap(result.first.toColumnMap());

      await _controlPlaneClient?.submitLead(submission);

      try {
        await _emailService.sendEnterpriseLeadEmail(
          recipientEmail: _recipientEmail,
          firstName: submission.firstName,
          lastName: submission.lastName,
          fullName: submission.fullName,
          organization: submission.organization,
          email: submission.email,
          phone: submission.phone,
          companySize: submission.companySize,
          industry: submission.industry,
          useCase: submission.useCase,
          timeline: submission.timeline,
          message: submission.message,
        );
      } catch (e, st) {
        print('Failed to send enterprise lead notification: $e\n$st');
      }

      return lead;
    } catch (e) {
      rethrow;
    }
  }
}
