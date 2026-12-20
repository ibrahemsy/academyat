import 'package:academiyat_app/screens/institution/institution_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Widget buildPage(Future<List<Map<String, dynamic>>> Function() loader) {
    return MaterialApp(
      home: InstitutionWorkspacePage(
        loadInstitutions: loader,
        loadInvitations: () async => <Map<String, dynamic>>[],
      ),
    );
  }

  testWidgets('shows real institution memberships and localized names', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        'slug': 'north-academy-group',
        'legalName': 'North Academy Group Ltd',
        'displayName': {'ar': 'مجموعة أكاديميات الشمال', 'en': 'North Academies Group'},
        'role': 'institution_owner',
        'institutionStatus': 'active',
        'membershipStatus': 'active',
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('مساحة إدارة المؤسسات'), findsOneWidget);
    expect(find.text('المؤسسات التي تنتمي إليها'), findsOneWidget);
    expect(find.text('مجموعة أكاديميات الشمال'), findsOneWidget);
    expect(find.text('North Academy Group Ltd • institution_owner • active'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('opening a listed institution passes its required profile fields', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: InstitutionWorkspacePage(
        loadInstitutions: () async => [
          {
            'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
            'legalName': 'North Academy Group Ltd',
            'displayName': {'ar': 'مجموعة أكاديميات الشمال', 'en': 'North Academies Group'},
            'countryCode': 'GB',
            'role': 'institution_owner',
            'institutionStatus': 'active',
            'membershipStatus': 'active',
          },
        ],
        loadInvitations: () async => <Map<String, dynamic>>[],
        buildInstitutionDetail: (institution) => InstitutionDetailPage(
          institutionId: institution['institutionId'] as String,
          institutionName: 'مجموعة أكاديميات الشمال',
          role: institution['role'] as String,
          legalName: institution['legalName'] as String,
          displayName: Map<String, dynamic>.from(institution['displayName'] as Map),
          countryCode: institution['countryCode'] as String,
          loadOverviewReport: () async => {
            'academyCount': 1,
            'activeLearnerCount': 0,
            'activeInstructorCount': 0,
            'activeEnrollmentCount': 0,
            'completedEnrollmentCount': 0,
          },
          loadCourseReport: () async => <Map<String, dynamic>>[],
          loadCourseProgressReport: () async => <Map<String, dynamic>>[],
          loadAssessmentPerformanceReport: () async => <Map<String, dynamic>>[],
          loadEnrollmentTrendReport: () async => <Map<String, dynamic>>[],
          loadMembers: () async => <Map<String, dynamic>>[],
          loadAcademies: () async => <Map<String, dynamic>>[],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('مجموعة أكاديميات الشمال').first);
    await tester.pumpAndSettle();

    expect(find.byType(InstitutionDetailPage), findsOneWidget);
    expect(find.text('مؤشرات المؤسسة'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty institution memberships have a clear explanation', (tester) async {
    await tester.pumpWidget(buildPage(() async => <Map<String, dynamic>>[]));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد عضويات مؤسسات نشطة لهذا الحساب.'), findsOneWidget);
    expect(find.textContaining('بعد قبول الدعوة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows pending invitations and accepts one before refreshing', (tester) async {
    var institutionLoads = 0;
    var invitationLoads = 0;
    String? acceptedId;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionWorkspacePage(
        loadInstitutions: () async {
          institutionLoads++;
          return institutionLoads == 1
              ? <Map<String, dynamic>>[]
              : [
                  {
                    'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
                    'legalName': 'North Academy Group Ltd',
                    'displayName': {'ar': 'مجموعة أكاديميات الشمال'},
                    'role': 'institution_admin',
                    'institutionStatus': 'active',
                  },
                ];
        },
        loadInvitations: () async {
          invitationLoads++;
          return invitationLoads == 1
              ? [
                  {
                    'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
                    'legalName': 'North Academy Group Ltd',
                    'displayName': {'ar': 'مجموعة أكاديميات الشمال'},
                    'role': 'institution_admin',
                    'invitedByEmail': 'owner@example.invalid',
                  },
                ]
              : <Map<String, dynamic>>[];
        },
        acceptInvitation: (id) async { acceptedId = id; },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('دعوات المؤسسات'), findsOneWidget);
    expect(find.text('قبول الدعوة'), findsOneWidget);
    await tester.tap(find.text('قبول الدعوة'));
    await tester.pumpAndSettle();

    expect(acceptedId, '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4');
    expect(find.text('مجموعة أكاديميات الشمال'), findsOneWidget);
    expect(find.text('دعوات المؤسسات'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recipient can decline an invitation and the inbox refreshes', (tester) async {
    var invitationLoads = 0;
    String? declinedId;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionWorkspacePage(
        loadInstitutions: () async => <Map<String, dynamic>>[],
        loadInvitations: () async {
          invitationLoads++;
          return invitationLoads == 1
              ? [
                  {
                    'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
                    'legalName': 'North Academy Group Ltd',
                    'displayName': {'ar': 'مجموعة أكاديميات الشمال'},
                    'role': 'institution_admin',
                    'invitedByEmail': 'owner@example.invalid',
                    'expiresAt': '2027-01-15T12:00:00Z',
                  },
                ]
              : <Map<String, dynamic>>[];
        },
        declineInvitation: (id) async { declinedId = id; },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('رفض'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('تنتهي:'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('تنتهي:'), findsOneWidget);
    await tester.tap(find.text('رفض'));
    await tester.pumpAndSettle();

    expect(declinedId, '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4');
    expect(find.text('دعوات المؤسسات'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('institution detail displays scoped academic overview metrics', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: InstitutionDetailPage(
        institutionId: '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        institutionName: 'مجموعة أكاديميات الشمال',
        role: 'institution_admin',
        legalName: 'North Academy Group Ltd',
        displayName: {'ar': 'مجموعة أكاديميات الشمال'},
        loadOverviewReport: () async => {
          'academyCount': 3,
          'activeLearnerCount': 120,
          'activeInstructorCount': 8,
          'activeEnrollmentCount': 95,
          'completedEnrollmentCount': 42,
        },
        loadCourseReport: () async => [
          {
            'academyId': 'academy-north',
            'courseId': 'accounting-1',
            'courseTitle': {'ar': 'المحاسبة المالية الأولى'},
            'activeEnrollmentCount': 20,
            'completedEnrollmentCount': 7,
            'enrolledLearnerCount': 24,
          },
        ],
        loadCourseProgressReport: () async => [
          {
            'academyId': 'academy-north',
            'courseId': 'accounting-1',
            'courseTitle': {'ar': 'المحاسبة المالية الأولى'},
            'enrolledLearnerCount': 24,
            'trackedLessonRecords': 40,
            'completedLessonRecords': 20,
            'inProgressLessonRecords': 10,
            'notStartedLessonRecords': 10,
            'averageRecordedProgress': 62.5,
          },
        ],
        loadAssessmentPerformanceReport: () async => [
          {
            'academyId': 'academy-north',
            'courseId': 'accounting-1',
            'courseTitle': {'ar': 'المحاسبة المالية الأولى'},
            'totalAttempts': 12,
            'submittedAttempts': 10,
            'evaluatedAttempts': 8,
            'passedAttempts': 6,
            'learnersWithSubmissions': 7,
            'passRatePercent': 75.0,
            'averageScorePercent': 81.5,
          },
        ],
        loadEnrollmentTrendReport: () async => [
          {'month': '2026-11', 'enrollmentCount': 8, 'learnerCount': 8},
          {'month': '2026-12', 'enrollmentCount': 12, 'learnerCount': 11},
        ],
        loadMembers: () async => <Map<String, dynamic>>[],
        loadAcademies: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مؤشرات المؤسسة'), findsOneWidget);
    expect(find.text('الأكاديميات'), findsOneWidget);
    expect(find.text('الطلاب النشطون'), findsOneWidget);
    expect(find.text('المدرسون النشطون'), findsOneWidget);
    expect(find.text('التسجيلات النشطة'), findsOneWidget);
    expect(find.text('الدورات المكتملة'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.textContaining('لا تتضمن الإيرادات'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('المحاسبة المالية الأولى'), 250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('التسجيلات حسب الدورة'), findsOneWidget);
    expect(find.text('المحاسبة المالية الأولى'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('تقدم الدروس المسجل حسب الدورة'), 250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('تقدم الدروس المسجل حسب الدورة'), findsOneWidget);
    expect(find.textContaining('62.5%'), findsOneWidget);
    expect(find.textContaining('المتوسط محسوب من سجلات الدروس الموجودة فقط'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('أداء الاختبارات حسب الدورة'), 250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('أداء الاختبارات حسب الدورة'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('نجاح 75.0%'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('نجاح 75.0%'), findsOneWidget);
    expect(find.textContaining('متوسط الدرجات 81.5%'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('2026-12'), 250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('اتجاه التسجيلات خلال 12 شهراً'), findsOneWidget);
    expect(find.text('2026-12'), findsOneWidget);
    expect(find.textContaining('12 تسجيل'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('institution admin can resend a pending invitation', (tester) async {
    var loads = 0;
    http.Request? resentRequest;
    final client = MockClient((request) async {
      resentRequest = request;
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(MaterialApp(
      home: InstitutionDetailPage(
        institutionId: '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        institutionName: 'مجموعة أكاديميات الشمال',
        role: 'institution_admin',
        legalName: 'North Academy Group Ltd',
        displayName: {'ar': 'مجموعة أكاديميات الشمال'},
        loadOverviewReport: () async => {
          'academyCount': 1,
          'activeLearnerCount': 0,
          'activeInstructorCount': 0,
          'activeEnrollmentCount': 0,
          'completedEnrollmentCount': 0,
        },
        loadMembers: () async {
          loads++;
          return [
            {
              'userId': 'c30b87f8-15e9-4f9a-a3de-6d43f3e5c77e',
              'email': 'invited@example.invalid',
              'role': 'institution_viewer',
              'status': 'pending',
              'expiresAt': '2027-01-15T12:00:00Z',
            },
          ];
        },
        loadAcademies: () async => <Map<String, dynamic>>[],
        loadCourseReport: () async => <Map<String, dynamic>>[],
        loadCourseProgressReport: () async => <Map<String, dynamic>>[],
        loadAssessmentPerformanceReport: () async => <Map<String, dynamic>>[],
        loadEnrollmentTrendReport: () async => <Map<String, dynamic>>[],
        httpClient: client,
        loadAccessToken: () async => 'test-access-token',
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byTooltip('إعادة إرسال الدعوة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('تنتهي:'), findsOneWidget);
    await tester.tap(find.byTooltip('إعادة إرسال الدعوة'));
    await tester.pumpAndSettle();
    expect(find.text('إعادة إرسال الدعوة'), findsWidgets);
    await tester.tap(find.text('إعادة الإرسال'));
    await tester.pumpAndSettle();

    expect(resentRequest?.method, 'POST');
    expect(
      resentRequest?.url.path,
      '/api/v1/institutions/7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4/members/c30b87f8-15e9-4f9a-a3de-6d43f3e5c77e/resend-invitation',
    );
    expect(resentRequest?.headers['authorization'], 'Bearer test-access-token');
    expect(loads, greaterThanOrEqualTo(2));
    expect(find.text('تم إصدار دعوة جديدة بصلاحية 30 يوماً.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('server failures offer retry but do not force login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(
        Exception('تعذر تحميل المؤسسات (HTTP 503)'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authentication failures offer retry and login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(
        Exception('انتهت الجلسة. سجّل الدخول مجدداً.'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('institution list can be refreshed', (tester) async {
    var loads = 0;
    await tester.pumpWidget(buildPage(() async {
      loads++;
      return [
        {
          'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
          'legalName': 'مؤسسة رقم $loads',
          'displayName': {'ar': 'مؤسسة رقم $loads'},
          'role': 'institution_owner',
          'institutionStatus': 'active',
        },
      ];
    }));
    await tester.pumpAndSettle();

    expect(find.text('مؤسسة رقم 1'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث المؤسسات'));
    await tester.pumpAndSettle();

    expect(loads, 2);
    expect(find.text('مؤسسة رقم 2'), findsOneWidget);
    expect(find.text('مؤسسة رقم 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('institution detail actions follow the complete institution role matrix',
      (tester) async {
    Widget pageFor(String role) => MaterialApp(
      home: InstitutionDetailPage(
        institutionId: '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        institutionName: 'مجموعة أكاديميات الشمال',
        role: role,
        legalName: 'North Academy Group Ltd',
        displayName: {'ar': 'مجموعة أكاديميات الشمال'},
        loadOverviewReport: () async => {
          'academyCount': 1,
          'activeLearnerCount': 3,
          'activeInstructorCount': 1,
          'activeEnrollmentCount': 2,
          'completedEnrollmentCount': 1,
        },
        loadCourseReport: () async => <Map<String, dynamic>>[],
        loadCourseProgressReport: () async => <Map<String, dynamic>>[],
        loadAssessmentPerformanceReport: () async => <Map<String, dynamic>>[],
        loadEnrollmentTrendReport: () async => <Map<String, dynamic>>[],
        loadMembers: () async => [
          {
            'userId': 'member-1',
            'email': 'member@example.invalid',
            'role': 'institution_admin',
            'status': 'active',
          },
          {
            'userId': 'member-2',
            'email': 'viewer@example.invalid',
            'role': 'institution_viewer',
            'status': 'active',
          },
        ],
        loadAcademies: () async => [
          {
            'academyId': 'academy-1',
            'displayName': {'ar': 'أكاديمية الشمال'},
            'stage': 'active',
            'status': 'active',
          },
        ],
      ),
    );

    for (final role in ['institution_owner', 'institution_admin']) {
      await tester.pumpWidget(pageFor(role));
      await tester.pumpAndSettle();
      expect(find.byTooltip('تعديل بيانات المؤسسة'), findsOneWidget,
          reason: 'role=$role');
      await tester.scrollUntilVisible(
        find.byTooltip('دعوة عضو'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byTooltip('دعوة عضو'), findsOneWidget, reason: 'role=$role');
      await tester.scrollUntilVisible(
        find.byTooltip('ربط أكاديمية'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byTooltip('ربط أكاديمية'), findsOneWidget, reason: 'role=$role');
      expect(find.byTooltip('فك ارتباط الأكاديمية'), findsOneWidget,
          reason: 'role=$role');
      expect(tester.takeException(), isNull);
    }

    await tester.pumpWidget(pageFor('institution_owner'));
    await tester.pumpAndSettle();
    // The active institution_admin is eligible; the active institution_viewer is not.
    await tester.scrollUntilVisible(
      find.byTooltip('نقل الملكية إلى هذا العضو'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byTooltip('نقل الملكية إلى هذا العضو'), findsOneWidget);

    await tester.pumpWidget(pageFor('institution_admin'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('نقل الملكية إلى هذا العضو'), findsNothing);

    await tester.pumpWidget(pageFor('institution_academic_manager'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('تعديل بيانات المؤسسة'), findsNothing);
    expect(find.byTooltip('دعوة عضو'), findsNothing);
    expect(find.byTooltip('ربط أكاديمية'), findsOneWidget);
    expect(find.byTooltip('فك ارتباط الأكاديمية'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('مؤشرات المؤسسة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('مؤشرات المؤسسة'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('member@example.invalid'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('member@example.invalid'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('أكاديمية الشمال'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('أكاديمية الشمال'), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (final role in ['institution_finance', 'institution_viewer']) {
      await tester.pumpWidget(pageFor(role));
      await tester.pumpAndSettle();
      expect(find.byTooltip('تعديل بيانات المؤسسة'), findsNothing,
          reason: 'role=$role');
      expect(find.byTooltip('دعوة عضو'), findsNothing, reason: 'role=$role');
      expect(find.byTooltip('ربط أكاديمية'), findsNothing, reason: 'role=$role');
      expect(find.byTooltip('فك ارتباط الأكاديمية'), findsNothing,
          reason: 'role=$role');
      await tester.scrollUntilVisible(
        find.text('مؤشرات المؤسسة'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('مؤشرات المؤسسة'), findsOneWidget, reason: 'role=$role');
      await tester.scrollUntilVisible(
        find.text('member@example.invalid'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('member@example.invalid'), findsOneWidget,
          reason: 'read-only member directory for role=$role');
      await tester.scrollUntilVisible(
        find.text('أكاديمية الشمال'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('أكاديمية الشمال'), findsOneWidget,
          reason: 'read-only academy directory for role=$role');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('finance role can open the institution ledger workspace', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: InstitutionDetailPage(
        institutionId: '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_finance',
        legalName: 'North Academy Group Ltd',
        displayName: {'ar': 'مؤسسة الشمال'},
        loadOverviewReport: () async => {
          'academyCount': 0,
          'activeLearnerCount': 0,
          'activeInstructorCount': 0,
          'activeEnrollmentCount': 0,
          'completedEnrollmentCount': 0,
        },
        loadCourseReport: () async => <Map<String, dynamic>>[],
        loadCourseProgressReport: () async => <Map<String, dynamic>>[],
        loadAssessmentPerformanceReport: () async => <Map<String, dynamic>>[],
        loadEnrollmentTrendReport: () async => <Map<String, dynamic>>[],
        loadMembers: () async => <Map<String, dynamic>>[],
        loadAcademies: () async => <Map<String, dynamic>>[],
        buildFinanceWorkspace: () => const Scaffold(
          body: Center(child: Text('Finance test workspace')),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('السجل المالي للمؤسسة'), findsOneWidget);
    await tester.tap(find.text('السجل المالي للمؤسسة'));
    await tester.pumpAndSettle();
    expect(find.text('Finance test workspace'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('academic manager does not see the institution finance entry point', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: InstitutionDetailPage(
        institutionId: '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_academic_manager',
        legalName: 'North Academy Group Ltd',
        displayName: {'ar': 'مؤسسة الشمال'},
        loadOverviewReport: () async => {
          'academyCount': 0,
          'activeLearnerCount': 0,
          'activeInstructorCount': 0,
          'activeEnrollmentCount': 0,
          'completedEnrollmentCount': 0,
        },
        loadCourseReport: () async => <Map<String, dynamic>>[],
        loadCourseProgressReport: () async => <Map<String, dynamic>>[],
        loadAssessmentPerformanceReport: () async => <Map<String, dynamic>>[],
        loadEnrollmentTrendReport: () async => <Map<String, dynamic>>[],
        loadMembers: () async => <Map<String, dynamic>>[],
        loadAcademies: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('السجل المالي للمؤسسة'), findsNothing);
    expect(tester.takeException(), isNull);
  });

}
