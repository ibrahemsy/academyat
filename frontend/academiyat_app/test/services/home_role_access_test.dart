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
        {'institutionId': 'institution-owner', 'role': 'institution_owner', 'institutionStatus': 'active', 'membershipStatus': 'active'},
      ],
    });

    expect(ordinaryMember.hasInstitutionWorkspace, isFalse);
    expect(suspendedAdmin.hasInstitutionWorkspace, isFalse);
    expect(activeOwner.hasInstitutionWorkspace, isTrue);
  });

  test('institution membership without a valid institution id fails closed', () {
    for (final institutionId in [null, '', '   ']) {
      final access = HomeRoleAccess.fromProfile({
        'institutions': [
          {
            'institutionId': institutionId,
            'role': 'institution_owner',
            'institutionStatus': 'active',
            'membershipStatus': 'active',
          },
        ],
      });
      expect(access.hasInstitutionWorkspace, isFalse,
          reason: 'institutionId=$institutionId');
    }
  });

  test('finance and viewer institution roles can open read-only workspace reports', () {
    for (final role in ['institution_finance', 'institution_viewer']) {
      final access = HomeRoleAccess.fromProfile({
        'institutions': [
          {
            'institutionId': 'institution-$role',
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


  test('blank academy ids never grant academy-scoped payment access', () {
    for (final academyId in [null, '', '   ']) {
      final access = HomeRoleAccess.fromProfile({
        'memberships': [
          {
            'academyId': academyId,
            'role': 'academy_admin',
            'status': 'active',
          },
        ],
      });
      expect(
        access.canManageAcademyPayments('   '),
        isFalse,
        reason: 'academyId=$academyId',
      );
      expect(
        access.canManageAcademyPayments('academy-1'),
        isFalse,
        reason: 'academyId=$academyId',
      );
    }

    final paddedId = HomeRoleAccess.fromProfile({
      'memberships': [
        {
          'academyId': '  academy-1  ',
          'role': 'academy_admin',
          'status': 'active',
        },
      ],
    });
    expect(paddedId.canManageAcademyPayments('academy-1'), isTrue);
    expect(paddedId.canManageAcademyPayments('  academy-1  '), isFalse);
  });

  test('academy payment actions are scoped to the active academy admin membership', () {
    final access = HomeRoleAccess.fromProfile({
      'role': 'student',
      'memberships': [
        {'academyId': 'academy-owned', 'role': 'academy_admin', 'status': 'active'},
        {'academyId': 'academy-paused', 'role': 'academy_admin', 'status': 'suspended'},
        {'academyId': 'academy-teaching', 'role': 'instructor', 'status': 'active'},
      ],
    });

    expect(access.canManageAcademyPayments('academy-owned'), isTrue);
    expect(access.canManageAcademyPayments('academy-paused'), isFalse);
    expect(access.canManageAcademyPayments('academy-teaching'), isFalse);
    expect(access.canManageAcademyPayments('unrelated-academy'), isFalse);
  });

  test('global super admin can manage academy payment queues across academies', () {
    final access = HomeRoleAccess.fromProfile({
      'role': 'super_admin',
      'memberships': [],
    });

    expect(access.canManageAcademyPayments('any-active-academy'), isTrue);
  });


  test('null profile grants no workspace capabilities', () {
    final access = HomeRoleAccess.fromProfile(null);
    expect(access.roles, isEmpty);
    expect(access.hasInstitutionWorkspace, isFalse);
    expect(access.canOpenInstructorWorkspace, isFalse);
  });

  test('all five active institution roles expose the institution workspace', () {
    for (final role in [
      'institution_owner',
      'institution_admin',
      'institution_academic_manager',
      'institution_finance',
      'institution_viewer',
    ]) {
      final access = HomeRoleAccess.fromProfile({
        'institutions': [
          {
            'institutionId': 'institution-$role',
            'role': role,
            'institutionStatus': 'active',
            'membershipStatus': 'active',
          },
        ],
      });
      expect(access.hasInstitutionWorkspace, isTrue, reason: 'role=$role');
    }
  });

  test('inactive institution or membership never exposes institution workspace', () {
    for (final statuses in [
      {'institutionStatus': 'suspended', 'membershipStatus': 'active'},
      {'institutionStatus': 'active', 'membershipStatus': 'suspended'},
      {'institutionStatus': 'active', 'membershipStatus': 'revoked'},
      {'institutionStatus': 'pending', 'membershipStatus': 'active'},
    ]) {
      final access = HomeRoleAccess.fromProfile({
        'institutions': [
          {
            'role': 'institution_owner',
            ...statuses,
          },
        ],
      });
      expect(access.hasInstitutionWorkspace, isFalse, reason: '$statuses');
    }
  });

  test('global super admin does not gain academy membership capabilities', () {
    final access = HomeRoleAccess.fromProfile({
      'role': 'super_admin',
      'memberships': [],
    });
    expect(access.isSuperAdmin, isTrue);
    expect(access.isAcademyAdmin, isFalse);
    expect(access.isInstructor, isFalse);
    expect(access.canOpenInstructorWorkspace, isFalse);
  });

  test('malformed institution invitation payload does not expose workspace', () {
    for (final invitations in [
      ['not-a-map'],
      [{}],
      [{'institutionId': '', 'role': 'institution_admin'}],
      [{'institutionId': '   ', 'role': 'institution_admin'}],
      [{'institutionId': 'institution-1', 'role': 'student'}],
    ]) {
      final access = HomeRoleAccess.fromProfile({
        'institutionInvitations': invitations,
      });
      expect(access.hasInstitutionWorkspace, isFalse, reason: '$invitations');
    }
  });
}
