/// Resolves navigation capabilities from the server-authoritative /auth/me payload.
/// This is a presentation filter only; API endpoints must enforce every permission.
class HomeRoleAccess {
  HomeRoleAccess._(
    this.roles,
    this.academyRoles,
    this.academyAdminIds,
    this.globalRole,
    this.hasInstitutionWorkspace,
  );

  final Set<String> roles;
  final Set<String> academyRoles;
  final Set<String> academyAdminIds;
  final String? globalRole;
  final bool hasInstitutionWorkspace;

  factory HomeRoleAccess.fromProfile(Map<String, dynamic>? profile) {
    final roles = <String>{};
    final academyRoles = <String>{};
    final academyAdminIds = <String>{};
    final globalRole = profile?['role']?.toString();
    if (globalRole != null && globalRole.isNotEmpty) roles.add(globalRole);

    final memberships = profile?['memberships'];
    if (memberships is List) {
      for (final item in memberships) {
        if (item is Map && item['status']?.toString() == 'active') {
          final role = item['role']?.toString();
          if (role != null && role.isNotEmpty) {
            roles.add(role);
            academyRoles.add(role);
            final academyId = item['academyId']?.toString();
            if (role == 'academy_admin' &&
                academyId != null &&
                academyId.trim().isNotEmpty) {
              academyAdminIds.add(academyId.trim());
            }
          }
        }
      }
    }

    // All active institution roles can open the institution workspace.
    // The page itself gates member/academy mutations to owner/admin roles.
    const institutionWorkspaceRoles = {
      'institution_owner',
      'institution_admin',
      'institution_academic_manager',
      'institution_finance',
      'institution_viewer',
    };
    final institutions = profile?['institutions'];
    final hasInstitutionWorkspaceMembership =
        institutions is List &&
        institutions.any((item) {
          if (item is! Map) return false;
          final institutionId = item['institutionId']?.toString();
          return institutionId != null &&
              institutionId.trim().isNotEmpty &&
              item['institutionStatus']?.toString() == 'active' &&
              item['membershipStatus']?.toString() == 'active' &&
              institutionWorkspaceRoles.contains(item['role']?.toString());
        });

    final invitations = profile?['institutionInvitations'];
    final hasPendingInstitutionInvitations =
        invitations is List &&
        invitations.any((item) {
          if (item is! Map) return false;
          final institutionId = item['institutionId']?.toString();
          final role = item['role']?.toString();
          return institutionId != null &&
              institutionId.trim().isNotEmpty &&
              institutionWorkspaceRoles.contains(role);
        });
    return HomeRoleAccess._(
      roles,
      academyRoles,
      academyAdminIds,
      globalRole,
      hasInstitutionWorkspaceMembership || hasPendingInstitutionInvitations,
    );
  }

  bool get isStudent => roles.contains('student');
  bool get isInstructor => academyRoles.contains('instructor');
  bool get isAcademyAdmin => academyRoles.contains('academy_admin');
  bool get isSuperAdmin => globalRole == 'super_admin';
  bool get canOpenInstructorWorkspace => isInstructor || isAcademyAdmin;

  /// Academy-scoped administrative actions must never be exposed merely
  /// because the account administers a different academy.
  bool canManageAcademyPayments(String academyId) =>
      isSuperAdmin || academyAdminIds.contains(academyId);
}
