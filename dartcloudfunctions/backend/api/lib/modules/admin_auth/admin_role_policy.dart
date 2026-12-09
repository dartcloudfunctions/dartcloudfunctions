import 'dart:io';

const String adminRoleViewer = 'viewer';
const String adminRoleAdmin = 'admin';
const String adminRoleSuperUser = 'super_user';

const Set<String> validAdminRoles = {
  adminRoleViewer,
  adminRoleAdmin,
  adminRoleSuperUser,
};

const Set<String> invitableAdminRoles = {adminRoleViewer, adminRoleAdmin};

const String _defaultSuperUserEmails = 'jandrews@aortem.io';

Set<String> configuredSuperUserEmails({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  final raw = env['ADMIN_SUPER_USER_EMAILS']?.trim();
  final source = raw == null || raw.isEmpty ? _defaultSuperUserEmails : raw;

  return source
      .split(',')
      .map((email) => email.trim().toLowerCase())
      .where((email) => email.isNotEmpty)
      .toSet();
}

bool isAllowedSuperUserEmail(String email, {Map<String, String>? environment}) {
  return configuredSuperUserEmails(
    environment: environment,
  ).contains(email.trim().toLowerCase());
}

int adminRoleLevel(String? role) {
  switch (role?.trim().toLowerCase()) {
    case adminRoleSuperUser:
      return 3;
    case adminRoleAdmin:
      return 2;
    case adminRoleViewer:
      return 1;
    default:
      return 0;
  }
}

bool isAdminInvitationRole(String? role) {
  if (role == null) return false;
  return invitableAdminRoles.contains(role.trim().toLowerCase());
}
