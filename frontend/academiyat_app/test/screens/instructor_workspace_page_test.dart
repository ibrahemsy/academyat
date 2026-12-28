import 'package:academiyat_app/screens/instructor/instructor_workspace_page.dart';
import 'package:academiyat_app/screens/catalogue/course_levels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('academy admin capability is independent of membership ordering', () {
    final memberships = [
      {
        'academyId': 'academy-1',
        'role': 'instructor',
        'status': 'active',
      },
      {
        'academyId': ' academy-1 ',
        'role': 'academy_admin',
        'status': 'active',
      },
      {
        'academyId': 'academy-2',
        'role': 'academy_admin',
        'status': 'suspended',
      },
      {
        'academyId': '   ',
        'role': 'academy_admin',
        'status': 'active',
      },
    ];

    expect(
      activeInstructorWorkspaceAcademyAdminIds(memberships),
      {'academy-1'},
    );
  });

  Widget buildPage(InstructorCoursesLoader loader) {
    return MaterialApp(home: InstructorWorkspacePage(loadCourses: loader));
  }

  test('active academy IDs are unique and preserve first-seen order', () {
    final memberships = [
      {'academyId': 'academy-1', 'role': 'instructor', 'status': 'active'},
      {'academyId': ' academy-2 ', 'role': 'academy_admin', 'status': 'active'},
      {'academyId': 'academy-1', 'role': 'academy_admin', 'status': 'active'},
      {'academyId': 'academy-3', 'role': 'instructor', 'status': 'suspended'},
      {'academyId': '   ', 'role': 'instructor', 'status': 'active'},
    ];

    expect(
      activeInstructorWorkspaceAcademyIds(memberships),
      ['academy-1', 'academy-2'],
    );
  });

  testWidgets('renders assigned courses and opens course tools', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'academyId': 'academy-north',
        'id': 'course-python',
        'title': {'ar': 'برمجة بايثون'},
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('مساحة المدرّس'), findsOneWidget);
    expect(find.text('برمجة بايثون'), findsOneWidget);
    await tester.tap(find.text('برمجة بايثون'));
    await tester.pumpAndSettle();
    expect(find.text('المستويات والدروس'), findsOneWidget);
    expect(find.text('تقدم الطلاب'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('passes course learning locales into instructor course tools',
      (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'academyId': 'academy-north',
        'id': 'course-turkish',
        'title': {'ar': 'دورة تركية', 'tr': 'Türkçe Kurs'},
        'learningProfile': {
          'instructionLocales': ['ar'],
          'targetLocales': ['tr'],
          'bridgeLocales': ['en'],
          'visibleLanguages': ['tr', 'en'],
          'showBridgeLanguage': true,
        },
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('Türkçe Kurs'), findsOneWidget);
    await tester.tap(find.text('Türkçe Kurs'));
    await tester.pumpAndSettle();
    final levelsAction = find.ancestor(
      of: find.text('المستويات والدروس'),
      matching: find.byType(ListTile),
    );
    await tester.ensureVisible(levelsAction);
    await tester.tap(levelsAction);
    // The sheet closes before the route is pushed; the destination then loads
    // remote data and keeps an indeterminate progress indicator visible.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.byType(CourseLevelsPage), findsOneWidget);
    final levelsPage = tester.widget<CourseLevelsPage>(
      find.byType(CourseLevelsPage),
    );
    expect(levelsPage.locales, ['tr', 'en']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a clear empty state when no courses are assigned', (tester) async {
    await tester.pumpWidget(buildPage(() async => <Map<String, dynamic>>[]));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد دورات مسندة إليك حالياً.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server errors offer retry without forcing sign-in', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(buildPage(() async {
      attempts++;
      if (attempts == 1) throw Exception('تعذر تحميل الدورات (HTTP 503)');
      return [
        {'academyId': 'academy-1', 'id': 'course-1', 'title': 'دورة تجريبية'},
      ];
    }));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('دورة تجريبية'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh reloads the assigned course list', (tester) async {
    var loads = 0;
    await tester.pumpWidget(buildPage(() async {
      loads++;
      return [
        {'academyId': 'academy-1', 'id': 'course-$loads', 'title': 'دورة $loads'},
      ];
    }));
    await tester.pumpAndSettle();

    expect(find.text('دورة 1'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(loads, 2);
    expect(find.text('دورة 2'), findsOneWidget);
    expect(find.text('دورة 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
