import 'package:academiyat_app/screens/instructor/student_progress_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildPage(
    Future<List<Map<String, dynamic>>> Function() loader, {
    String academyId = 'academy-demo',
    String courseId = 'course-demo',
    String? courseTitle,
    bool academyAdminAccess = false,
  }) {
    return MaterialApp(
      home: StudentProgressPage(
        academyId: academyId,
        courseId: courseId,
        courseTitle: courseTitle,
        academyAdminAccess: academyAdminAccess,
        loadLearners: loader,
      ),
    );
  }

  testWidgets('reloads learner progress when the same page is reused for another course', (tester) async {
    var firstCourseLoads = 0;
    var secondCourseLoads = 0;

    Widget pageFor(String courseId) => buildPage(
          () async {
            if (courseId == 'course-one') {
              firstCourseLoads++;
              return [
                {'email': 'first-course@example.test', 'averageProgressPercent': 40},
              ];
            }
            secondCourseLoads++;
            return [
              {'email': 'second-course@example.test', 'averageProgressPercent': 85},
            ];
          },
          courseId: courseId,
        );

    await tester.pumpWidget(pageFor('course-one'));
    await tester.pumpAndSettle();
    expect(find.text('first-course@example.test'), findsOneWidget);
    expect(firstCourseLoads, 1);

    await tester.pumpWidget(pageFor('course-two'));
    await tester.pumpAndSettle();
    expect(secondCourseLoads, 1);
    expect(find.text('second-course@example.test'), findsOneWidget);
    expect(find.text('first-course@example.test'), findsNothing);
    expect(find.text('85%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reloads progress when the access role changes for the same course', (tester) async {
    var loads = 0;
    Widget pageFor(bool adminAccess) => buildPage(
          () async {
            loads++;
            return [
              {'email': adminAccess ? 'admin-view@example.test' : 'instructor-view@example.test'},
            ];
          },
          academyAdminAccess: adminAccess,
        );

    await tester.pumpWidget(pageFor(false));
    await tester.pumpAndSettle();
    expect(find.text('instructor-view@example.test'), findsOneWidget);
    expect(loads, 1);

    await tester.pumpWidget(pageFor(true));
    await tester.pumpAndSettle();
    expect(find.text('admin-view@example.test'), findsOneWidget);
    expect(find.text('instructor-view@example.test'), findsNothing);
    expect(loads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the course title instead of its internal ID', (tester) async {
    await tester.pumpWidget(buildPage(
      () async => <Map<String, dynamic>>[],
      courseId: 'course-uuid-123',
      courseTitle: 'أساسيات البرمجة',
    ));
    await tester.pumpAndSettle();

    expect(find.text('تقدم الطلاب — أساسيات البرمجة'), findsOneWidget);
    expect(find.text('تقدم الطلاب — course-uuid-123'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty learner list has a clear empty state and refresh action', (tester) async {
    var loads = 0;
    await tester.pumpWidget(buildPage(() async {
      loads++;
      return <Map<String, dynamic>>[];
    }));
    await tester.pumpAndSettle();

    expect(loads, 1);
    expect(find.text('لا يوجد طلاب مسجلون في هذه الدورة حتى الآن.'), findsOneWidget);
    expect(find.text('ستظهر بيانات التقدم هنا بعد تسجيل أول طالب في الدورة.'), findsOneWidget);
    expect(find.text('تحديث القائمة'), findsOneWidget);

    await tester.tap(find.text('تحديث القائمة'));
    await tester.pumpAndSettle();
    expect(loads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server errors offer retry without incorrectly prompting login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(
        Exception('تعذر تحميل تقدم الطلاب (HTTP 503).'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل تقدم الطلاب (HTTP 503).'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authentication errors offer both retry and login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(Exception('سجّل الدخول.')),
    ));
    await tester.pumpAndSettle();

    expect(find.text('سجّل الدخول.'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('uses the API studentId when the email is unavailable', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {'studentId': 'student-api-id-42', 'averageProgressPercent': 20},
    ]));
    await tester.pumpAndSettle();

    expect(find.text('student-api-id-42'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tolerates numeric strings and malformed optional metrics', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'email': 'legacy-learner@example.test',
        'averageProgressPercent': '125',
        'completedLessons': '7',
        'trackedLessons': 'bad-value',
        'assessmentAttempts': '3',
        'averageAssessmentScore': 'not-a-score',
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('legacy-learner@example.test'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('إنجاز الدروس: 7 من 0'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('متوسط العلامة'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders learner progress, assessment and certificate metrics', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'email': 'learner@example.com',
        'averageProgressPercent': 65,
        'completedLessons': 13,
        'trackedLessons': 20,
        'assessmentAttempts': 4,
        'averageAssessmentScore': 82.5,
        'hasIssuedCertificate': true,
        'enrollmentStatus': 'active',
        'enrolledAt': '2026-11-01T10:00:00Z',
        'lastActivityAt': '2026-12-10T09:30:00Z',
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('learner@example.com'), findsOneWidget);
    expect(find.text('65%'), findsOneWidget);
    expect(find.text('إنجاز الدروس: 13 من 20'), findsOneWidget);
    expect(find.text('محاولات الاختبارات'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('82.5%'), findsOneWidget);
    expect(find.text('صادرة'), findsOneWidget);
    expect(find.text('نشط'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
