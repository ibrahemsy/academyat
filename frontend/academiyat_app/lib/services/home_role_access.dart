/// Resolves navigation capabilities from the server-authoritative /auth/me payload.
/// This is a presentation filter only; API endpoints must enforce every permission.
class HomeRoleAccess {
  HomeRoleAccess._(this.roles, this.hasInstitutionWorkspace);

  final Set<String> roles;
  final bool hasInstitutionWorkspace;

  factory HomeRoleAccess.fromProfile(Map<String, dynamic>? profile) {
    final roles = <String>{};
    final globalRole = profile?['role']?.toString();
    if (globalRole != null && globalRole.isNotEmpty) roles.add(globalRole);

    final memberships = profile?['memberships'];
    if (memberships is List) {
      for (final item in memberships) {
        if (item is Map && item['status']?.toString() == 'active') {
          final role = item['role']?.toString();
          if (role != null && role.isNotEmpty) roles.add(role);
        }
      }
    }

    const institutionManagementRoles = {
      'institution_owner',
      'institution_admin',
      'institution_academic_manager',
    };
    final institutions = profile?['institutions'];
    final hasInstitutionWorkspace = institutions is List && institutions.any((item) {
      if (item is! Map) return false;
      return item['institutionStatus']?.toString() == 'active' &&
          item['membershipStatus']?.toString() == 'active' &&
          institutionManagementRoles.contains(item['role']?.toString());
    });

    return HomeRoleAccess._(roles, hasInstitutionWorkspace);
  }

  bool get isStudent => roles.contains('student');
  bool get isInstructor => roles.contains('instructor');
  bool get isAcademyAdmin => roles.contains('academy_admin');
  bool get isSuperAdmin => roles.contains('super_admin');
  bool get canOpenInstructorWorkspace => isInstructor || isAcademyAdmin || isSuperAdmin;
}
