import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_form_controller.dart';
import 'package:dartcloudfunctions_api/modules/enterprise_form/enterprise_service_form.dart';
import 'package:dartcloudfunctions_core/entities/enterpise_form.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';

void main() {
  group('EnterpriseController.createEnterpriseLead', () {
    test('accepts the new structured snake_case payload', () async {
      final service = _FakeEnterpriseLeadService();
      final controller = EnterpriseController(service);

      final response = await controller.createEnterpriseLead(
        _jsonRequest({
          'first_name': 'Ada',
          'last_name': 'Lovelace',
          'email': 'ada@example.com',
          'organization': 'Analytical Engines',
          'company_size': '51 - 200',
          'industry': 'Software',
          'use_case': 'Scale serverless workloads',
          'timeline': 'Q2 2026',
          'message': 'Need SSO and regional isolation.',
        }),
      );

      expect(response.statusCode, 200);
      expect(service.submission, isNotNull);
      expect(service.submission!.firstName, 'Ada');
      expect(service.submission!.lastName, 'Lovelace');
      expect(service.submission!.fullName, 'Ada Lovelace');
      expect(service.submission!.organization, 'Analytical Engines');
      expect(service.submission!.companySize, '51 - 200');
      expect(service.submission!.industry, 'Software');
      expect(service.submission!.useCase, 'Scale serverless workloads');
      expect(service.submission!.timeline, 'Q2 2026');
      expect(service.submission!.phone, isNull);

      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      final lead = payload['lead'] as Map<String, dynamic>;
      expect(payload['success'], isTrue);
      expect(lead['first_name'], 'Ada');
      expect(lead['last_name'], 'Lovelace');
      expect(lead['full_name'], 'Ada Lovelace');
      expect(lead['industry'], 'Software');
    });

    test('rejects camelCase aliases and requires snake_case fields', () async {
      final service = _FakeEnterpriseLeadService();
      final controller = EnterpriseController(service);

      final response = await controller.createEnterpriseLead(
        _jsonRequest({
          'firstName': 'Grace',
          'lastName': 'Hopper',
          'company': 'US Navy',
          'email': 'grace@example.com',
          'industry': 'Government',
          'useCase': 'Modernize deployment workflows',
          'timeline': 'Immediate',
          'companySize': '201 - 500',
          'message': 'Need a deployment review.',
        }),
      );

      expect(response.statusCode, 400);
      expect(service.submission, isNull);

      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(payload['missing_fields'], contains('first_name'));
      expect(payload['missing_fields'], contains('last_name'));
      expect(payload['missing_fields'], contains('organization'));
      expect(payload['missing_fields'], contains('company_size'));
    });

    test('rejects the legacy full_name payload', () async {
      final service = _FakeEnterpriseLeadService();
      final controller = EnterpriseController(service);

      final response = await controller.createEnterpriseLead(
        _jsonRequest({
          'full_name': 'Alan Turing',
          'email': 'alan@example.com',
          'phone': '+1 555 0100',
          'organization': 'Bletchley Park',
          'company_size': '11 - 50',
          'message': 'Legacy client payload',
        }),
      );

      expect(response.statusCode, 400);
      expect(service.submission, isNull);

      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(payload['missing_fields'], contains('first_name'));
      expect(payload['missing_fields'], contains('last_name'));
    });

    test('returns 400 with the missing canonical fields', () async {
      final service = _FakeEnterpriseLeadService();
      final controller = EnterpriseController(service);

      final response = await controller.createEnterpriseLead(
        _jsonRequest({'email': 'missing@example.com'}),
      );

      expect(response.statusCode, 400);
      expect(service.submission, isNull);

      final payload =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(payload['success'], isFalse);
      expect(payload['error'], 'Missing required fields.');
      expect(payload['missing_fields'], contains('organization'));
      expect(payload['missing_fields'], contains('company_size'));
      expect(payload['missing_fields'], contains('first_name'));
      expect(payload['missing_fields'], contains('last_name'));
    });
  });
}

Request _jsonRequest(Map<String, dynamic> body) {
  return Request(
    'POST',
    Uri.parse('http://localhost/api/v1/enterprise/enterprise-signup'),
    headers: {'content-type': 'application/json'},
    body: jsonEncode(body),
  );
}

class _FakeEnterpriseLeadService implements EnterpriseLeadService {
  EnterpriseLeadSubmission? submission;

  @override
  Future<EnterpriseLead> createEnterpriseLead(
    EnterpriseLeadSubmission submission,
  ) async {
    this.submission = submission;

    return EnterpriseLead(
      id: 'lead_123',
      firstName: submission.firstName,
      lastName: submission.lastName,
      fullName: submission.fullName,
      email: submission.email,
      phone: submission.phone,
      organization: submission.organization,
      companySize: submission.companySize,
      industry: submission.industry,
      useCase: submission.useCase,
      timeline: submission.timeline,
      message: submission.message,
      createdAt: DateTime.parse('2026-03-13T00:00:00Z'),
    );
  }
}
