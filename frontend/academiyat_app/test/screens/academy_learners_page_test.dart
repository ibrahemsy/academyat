import 'package:academiyat_app/screens/admin/academy_learners_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page({
    required Future<List<Map<String, dynamic>>> Function() courses,
    required Future<List<Map<String, dynamic>>> Function(String) learners,
  }) => MaterialApp(home: AcademyLearnersPage(
        academyId: 'academy-demo',
        loadCourses: courses,
        loadLearners: learners,
      ));

  testWidgets('shows learner progress, completion and certificate metrics', (tester) async {
    await tester.pumpWidget(page(
      courses: () async => [{'id': 'python', 'title': {'ar': 'بايثون'}}],
      learners: (id) async => [{
        'userId': 'student-1',
        'email': 'learner@example.test',
        'enrollmentStatus': 'completed',
        'hasIssuedCertificate': true,
        'averageProgressPercent': 100,
        'completedLessons': 12,
        'trackedLessons': 12,
        'assessmentAttempts': 3,
        'averageAssessmentScore': 92,
        'enrolledAt': '2026-01-02T00:00:00Z',
        'lastActivityAt': '2026-01-03T00:00:00Z',
      }],
    ));
    await tester.pumpAndSettle();
    expect(find.text('بايثون'), findsOneWidget);
    expect(find.text('learner@example.test'), findsOneWidget);
    expect(find.text('أكملوا الدورة'), findsOneWidget);
    expect(find.text('حصلوا على شهادة'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows empty course and learner states clearly', (tester) async {
    await tester.pumpWidget(page(
      courses: () async => [{'id': 'empty', 'title': 'دورة فارغة'}],
      learners: (_) async => [],
    ));
    await tester.pumpAndSettle();
    expect(find.text('لا يوجد طلاب مسجلون في هذه الدورة حالياً.'), findsOneWidget);
    expect(find.text('النتائج المعروضة: 0 من 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters learners by email and can clear the search', (tester) async {
    await tester.pumpWidget(page(
      courses: () async => [{'id': 'course', 'title': 'الدورة'}],
      learners: (_) async => [
        {'userId': 'one', 'email': 'first@example.test', 'enrollmentStatus': 'active'},
        {'userId': 'two', 'email': 'second@example.test', 'enrollmentStatus': 'completed'},
      ],
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'second@');
    await tester.pumpAndSettle();
    expect(find.text('second@example.test'), findsOneWidget);
    expect(find.text('first@example.test'), findsNothing);
    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(find.text('first@example.test'), findsOneWidget);
    expect(find.text('second@example.test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resets learner search and status filter when changing course', (tester) async {
    await tester.pumpWidget(page(
      courses: () async => [
        {'id': 'course-one', 'title': 'الدورة الأولى'},
        {'id': 'course-two', 'title': 'الدورة الثانية'},
      ],
      learners: (id) async => id == 'course-one'
          ? [
              {'userId': 'one', 'email': 'first@example.test', 'enrollmentStatus': 'active'},
              {'userId': 'two', 'email': 'second@example.test', 'enrollmentStatus': 'completed'},
            ]
          : [
              {'userId': 'three', 'email': 'third@example.test', 'enrollmentStatus': 'active'},
            ],
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'second@');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مكتمل').last);
    await tester.pumpAndSettle();
    expect(find.text('second@example.test'), findsOneWidget);
    expect(find.text('first@example.test'), findsNothing);

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الدورة الثانية').last);
    await tester.pumpAndSettle();

    expect(find.text('third@example.test'), findsOneWidget);
    expect(find.text('النتائج المعروضة: 1 من 1'), findsOneWidget);
    expect(find.text('لا توجد نتائج مطابقة للبحث أو حالة التسجيل.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tolerates numeric strings and malformed optional metrics', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(page(
      courses: () async => [{'id': 'legacy', 'title': 'دورة قديمة'}],
      learners: (_) async => [
        {
          'studentId': 'legacy-student',
          'email': 'legacy@example.test',
          'enrollmentStatus': 'active',
          'averageProgressPercent': '135',
          'averageAssessmentScore': '91.5',
          'completedLessons': '4',
          'trackedLessons': '5',
        },
        {
          'studentId': 'malformed-student',
          'email': 'malformed@example.test',
          'enrollmentStatus': 'active',
          'averageProgressPercent': 'not-a-number',
          'averageAssessmentScore': {'invalid': true},
        },
      ],
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('legacy@example.test'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('malformed@example.test'));
    await tester.pumpAndSettle();

    expect(find.text('100%'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('91.5%'), findsOneWidget);
    expect(find.text('متوسط نتائج الاختبارات'), findsNWidgets(2));
    expect(find.text('—'), findsWidgets);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('retries learner loading after a temporary failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(
      courses: () async => [{'id': 'course', 'title': 'الدورة'}],
      learners: (_) async {
        calls++;
        if (calls == 1) throw Exception('تعذر تحميل الطلاب (HTTP 503).');
        return [{'email': 'recovered@example.test', 'enrollmentStatus': 'active'}];
      },
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('recovered@example.test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
