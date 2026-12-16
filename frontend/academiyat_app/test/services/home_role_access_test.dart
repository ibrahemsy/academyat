import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/services/home_role_access.dart';

void main() {
  test('reads global role and only active academy memberships', () {
    final access = HomeRoleAccess.fromProfile({
      'role': 'student',
      'memberships': [
        {'role': 'instructor', 'status': 'active'},
        {'role': 'academy_admin', 'status': 'suspended'},
      ],
    });

    expect(access.isStudent, isTrue);
    expect(access.isInstructor, isTrue);
    expect(access.isAcademyAdmin, isFalse);
    expect(access.isSuperAdmin, isFalse);
  });

  test('institution workspace requires active management membership', () {
    final ordinaryMember = HomeRoleAccess.fromProfile({
      'institutions': [
        {'role': 'institution_member', 'institutionStatus': 'active', 'membershipStatus': 'active'},
      ],
    });
    final suspendedAdmin = HomeRoleAccess.fromProfile({
      'institutions': [
        {'role': 'institution_admin', 'institutionStatus': 'active', 'membershipStatus': 'suspended'},
      ],
    });
    final activeOwner = HomeRoleAccess.fromProfile({
      'institutions': [
        {'role': 'institution_owner', 'institutionStatus': 'active', 'membershipStatus': 'active'},
      ],
    });

    expect(ordinaryMember.hasInstitutionWorkspace, isFalse);
    expect(suspendedAdmin.hasInstitutionWorkspace, isFalse);
    expect(activeOwner.hasInstitutionWorkspace, isTrue);
  });

  test('finance and viewer institution roles can open read-only workspace reports', () {
    for (final role in ['institution_finance', 'institution_viewer']) {
      final access = HomeRoleAccess.fromProfile({
        'institutions': [
          {
            'role': role,
            'institutionStatus': 'active',
            'membershipStatus': 'active',
          },
        ],
      });
      expect(access.hasInstitutionWorkspace, isTrue, reason: 'role=$role');
    }
  });

  test('pending institution invitation exposes invitation acceptance screen', () {
    final access = HomeRoleAccess.fromProfile({
      'institutionInvitations': [
        {'institutionId': 'pending-invitation', 'role': 'institution_academic_manager'},
      ],
    });
    expect(access.hasInstitutionWorkspace, isTrue);
  });

  test('academy administrators can open instructor workspace too', () {
    final access = HomeRoleAccess.fromProfile({
      'memberships': [
        {'role': 'academy_admin', 'status': 'active'},
      ],
    });
    expect(access.canOpenInstructorWorkspace, isTrue);
  });

  test('global academy admin role without active membership grants no academy workspace', () {
    final access = HomeRoleAccess.fromProfile({'role': 'academy_admin', 'memberships': []});
    expect(access.isAcademyAdmin, isFalse);
    expect(access.isSuperAdmin, isFalse);
    expect(access.canOpenInstructorWorkspace, isFalse);
  });

  test('global instructor role without active academy membership has no instructor workspace', () {
    final access = HomeRoleAccess.fromProfile({'role': 'instructor', 'memberships': []});
    expect(access.isInstructor, isFalse);
    expect(access.canOpenInstructorWorkspace, isFalse);
  });

  test('only the server global role grants super-admin navigation', () {
    final globalSuperAdmin = HomeRoleAccess.fromProfile({
      'role': 'super_admin',
      'memberships': [],
    });
    final academyMembershipWithSuperAdminLabel = HomeRoleAccess.fromProfile({
      'role': 'student',
      'memberships': [
        {'role': 'super_admin', 'status': 'active'},
      ],
    });
    final inactiveGlobalRole = HomeRoleAccess.fromProfile({
      'role': 'student',
      'memberships': [
        {'role': 'super_admin', 'status': 'suspended'},
      ],
    });

    expect(globalSuperAdmin.isSuperAdmin, isTrue);
    expect(academyMembershipWithSuperAdminLabel.isSuperAdmin, isFalse);
    expect(inactiveGlobalRole.isSuperAdmin, isFalse);
  });

  test('only active institution invitations are surfaced by the API contract', () {
    // /auth/me obtains this list from ListInvitationsForUserAsync, which
    // filters pending, unexpired invitations for active institutions.
    final access = HomeRoleAccess.fromProfile({
      'institutionInvitations': [
        {'institutionId': 'pending-active-invitation', 'role': 'institution_viewer'},
      ],
    });
    expect(access.hasInstitutionWorkspace, isTrue);
    expect(
      HomeRoleAccess.fromProfile({'institutionInvitations': []}).hasInstitutionWorkspace,
      isFalse,
    );
  });

  test('null profile grants no workspace capabilities', () {
    final access = HomeRoleAccess.fromProfile(null);
    expect(access.roles, isEmpty);
    expect(access.hasInstitutionWorkspace, isFalse);
    expect(access.canOpenInstructorWorkspace, isFalse);
  });
}
