const Set<String> managedTeamRoles = {'owner', 'admin', 'editor', 'viewer'};

String? normalizeManagedTeamRole(String role) {
  final normalized = role.trim().toLowerCase();
  return managedTeamRoles.contains(normalized) ? normalized : null;
}

class TeamRoleChangeException implements Exception {
  final String message;

  const TeamRoleChangeException(this.message);

  @override
  String toString() => message;
}

void assertTeamRoleChangeAllowed({
  required String requesterRole,
  required String? requesterTenantId,
  required String targetRole,
  required String? targetTenantId,
  required String newRole,
  required bool targetIsActive,
  required int activeOwnerCount,
}) {
  if (!managedTeamRoles.contains(newRole)) {
    throw TeamRoleChangeException(
      'Invalid role. Must be one of: owner, admin, editor, viewer',
    );
  }

  if (!{'owner', 'admin'}.contains(requesterRole)) {
    throw TeamRoleChangeException(
      'Unauthorized: Only owners or admins can update roles',
    );
  }

  if (requesterTenantId == null || requesterTenantId.isEmpty) {
    throw TeamRoleChangeException('Requester has no tenant');
  }

  if (targetTenantId == null || targetTenantId != requesterTenantId) {
    throw TeamRoleChangeException('Target user not found in requester tenant');
  }

  if (!targetIsActive) {
    throw TeamRoleChangeException('Target user is already inactive');
  }

  if (targetRole == 'owner' && requesterRole != 'owner') {
    throw TeamRoleChangeException(
      'Unauthorized: Only owners can change an owner role',
    );
  }

  if (newRole == 'owner' && requesterRole != 'owner') {
    throw TeamRoleChangeException(
      'Unauthorized: Only owners can grant owner role',
    );
  }

  if (targetRole == 'owner' && newRole != 'owner' && activeOwnerCount <= 1) {
    throw TeamRoleChangeException(
      'Cannot demote the only owner in the organization',
    );
  }
}
