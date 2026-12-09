import 'dart:convert';

import 'package:dartcloudfunctions_api/modules/integration/gcp_workload_identity.dart';

class GcpWifSetupInstruction {
  final String title;
  final String description;
  final String role;
  final String member;
  final String subject;
  final String command;

  const GcpWifSetupInstruction({
    required this.title,
    required this.description,
    required this.role,
    required this.member,
    required this.subject,
    required this.command,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'description': description,
    'role': role,
    'member': member,
    'subject': subject,
    'command': command,
  };
}

class GcpWifVerificationException implements Exception {
  final int statusCode;
  final String code;
  final String message;
  final Map<String, dynamic> details;
  final GcpWifSetupInstruction? suggestedFix;

  const GcpWifVerificationException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.details = const {},
    this.suggestedFix,
  });

  Map<String, dynamic> toResponseJson() => {
    'success': false,
    'error': message,
    'errorCode': code,
    if (details.isNotEmpty) 'details': details,
    if (suggestedFix != null) 'suggestedFix': suggestedFix!.toJson(),
  };

  @override
  String toString() => message;
}

GcpWifSetupInstruction buildGcpWifSetupInstruction({
  required String serviceAccountEmail,
  required GcpWorkloadIdentitySettings workloadIdentity,
  required String subject,
}) {
  final member = buildGcpWorkloadIdentityPrincipal(
    projectNumber: workloadIdentity.projectNumber,
    pool: workloadIdentity.pool,
    subject: subject,
  );

  return GcpWifSetupInstruction(
    title: 'Grant workload identity impersonation access',
    description:
        'Grant the configured workload identity principal permission to '
        'impersonate your GCP service account, then verify the connection.',
    role: 'roles/iam.workloadIdentityUser',
    member: member,
    subject: subject,
    command: [
      'gcloud iam service-accounts add-iam-policy-binding \\',
      '  $serviceAccountEmail \\',
      '  --role="roles/iam.workloadIdentityUser" \\',
      '  --member="$member"',
    ].join('\n'),
  );
}

String buildGcpWorkloadIdentityPrincipal({
  required String projectNumber,
  required String pool,
  required String subject,
}) {
  return 'principal://iam.googleapis.com/projects/$projectNumber/'
      'locations/global/workloadIdentityPools/$pool/subject/$subject';
}

GcpWifVerificationException buildGcpWifImpersonationDeniedException({
  required String serviceAccountEmail,
  required GcpWorkloadIdentitySettings workloadIdentity,
  required String subject,
  required int upstreamStatusCode,
  required String upstreamBody,
}) {
  final suggestedFix = buildGcpWifSetupInstruction(
    serviceAccountEmail: serviceAccountEmail,
    workloadIdentity: workloadIdentity,
    subject: subject,
  );
  final upstreamError = _extractUpstreamError(upstreamBody);
  final missingPermission = _extractMissingPermission(upstreamBody);

  final action = missingPermission == 'iam.serviceAccounts.getAccessToken'
      ? 'generate an access token for'
      : 'impersonate';

  return GcpWifVerificationException(
    statusCode: 403,
    code: 'WORKLOAD_IDENTITY_BINDING_MISSING',
    message:
        'GCP service account impersonation failed. '
        'The configured workload identity principal cannot $action '
        '$serviceAccountEmail.',
    details: {
      'serviceAccountEmail': serviceAccountEmail,
      'workloadIdentityProjectNumber': workloadIdentity.projectNumber,
      'workloadIdentityPool': workloadIdentity.pool,
      'workloadIdentityProvider': workloadIdentity.provider,
      'subject': subject,
      'principal': suggestedFix.member,
      'upstreamStatusCode': upstreamStatusCode,
      if (missingPermission != null) 'missingPermission': missingPermission,
      if (upstreamError != null) 'upstreamError': upstreamError,
    },
    suggestedFix: suggestedFix,
  );
}

Map<String, dynamic>? _decodeJsonObject(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
  } catch (_) {
    return null;
  }
  return null;
}

String? _extractUpstreamError(String raw) {
  final decoded = _decodeJsonObject(raw);
  return decoded?['error']?['message']?.toString();
}

String? _extractMissingPermission(String raw) {
  final decoded = _decodeJsonObject(raw);
  final details = decoded?['error']?['details'];
  if (details is! List) {
    return null;
  }

  for (final detail in details) {
    if (detail is Map<String, dynamic>) {
      final permission = detail['metadata']?['permission']?.toString();
      if (permission != null && permission.isNotEmpty) {
        return permission;
      }
    }
  }

  return null;
}
