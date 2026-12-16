/// Resolves navigation capabilities from the server-authoritative /auth/me payload.
/// This is a presentation filter only; API endpoints must enforce every permission.
class HomeRoleAccess {
  HomeRoleAccess._(this.roles, this.academyRoles, this.globalRole, this.hasInstitutionWorkspace);

  final Set<String> roles;
  final Set<String> academyRoles;
  final String? globalRole;
  final bool hasInstitutionWorkspace;

  factory HomeRoleAccess.fromProfile(Map<String, dynamic>? profile) {
    final roles = <String>{};
    final academyRoles = <String>{};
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
    final hasInstitutionWorkspaceMembership = institutions is List && institutions.any((item) {
      if (item is! Map) return false;
      return item['institutionStatus']?.toString() == 'active' &&
          item['membershipStatus']?.toString() == 'active' &&
          institutionWorkspaceRoles.contains(item['role']?.toString());
    });

    final invitations = profile?['institutionInvitations'];
    final hasPendingInstitutionInvitations = invitations is List && invitations.isNotEmpty;
    return HomeRoleAccess._(
      roles,
      academyRoles,
      globalRole,
      hasInstitutionManagementMembership || hasPendingInstitutionInvitations,
    );
  }

  bool get isStudent => roles.contains('student');
  bool get isInstructor => academyRoles.contains('instructor');
  bool get isAcademyAdmin => academyRoles.contains('academy_admin');
  bool get isSuperAdmin => globalRole == 'super_admin';
  bool get canOpenInstructorWorkspace => isInstructor || isAcademyAdmin;
}
