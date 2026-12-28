import 'package:academiyat_app/screens/admin/academy_courses_page.dart';
import 'package:academiyat_app/screens/catalogue/course_levels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page(
    AcademyCoursesLoader load, {
    AcademyCourseCreator? createCourse,
  }) =>
      MaterialApp(
        home: AcademyCoursesPage(
          academyId: 'academy-1',
          loadCourses: load,
          createCourse: createCourse,
        ),
      );

  testWidgets('validates course identifiers and localized titles before creation',
      (tester) async {
    await tester.pumpWidget(page(() async => []));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('إنشاء برنامج / دورة'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'invalid course id');
    await tester.enterText(fields.at(1), 'دورة تجريبية');
    await tester.enterText(fields.at(2), 'Test course');
    await tester.ensureVisible(find.text('إنشاء الدورة'));
    await tester.tap(find.text('إنشاء الدورة'));
    await tester.pumpAndSettle();

    expect(
      find.text('أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.'),
      findsOneWidget,
    );
    expect(find.text('إنشاء برنامج / دورة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('creates a language course with its full learning profile',
      (tester) async {
    Map<String, dynamic>? created;
    await tester.pumpWidget(page(
      () async => [],
      createCourse: (course) async {
        created = course;
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'turkish-a1');
    await tester.enterText(fields.at(1), 'تعلم التركية');
    await tester.enterText(fields.at(2), 'Learn Turkish');

    final languageProfileToggle =
        find.byKey(const ValueKey('course-language-profile-toggle'));
    await tester.ensureVisible(languageProfileToggle);
    await tester.tap(languageProfileToggle);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('course-instruction-locale')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('course-target-locale')), findsOneWidget);
    expect(find.byKey(const ValueKey('course-bridge-locale')), findsOneWidget);

    final targetLocaleDropdown =
        find.byKey(const ValueKey('course-target-locale'));
    await tester.ensureVisible(targetLocaleDropdown);
    await tester.tap(targetLocaleDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('الألمانية (de)').last);
    await tester.pumpAndSettle();

    final bridgeLanguageToggle =
        find.byKey(const ValueKey('course-show-bridge-language'));
    await tester.ensureVisible(bridgeLanguageToggle);
    await tester.tap(bridgeLanguageToggle);
    await tester.pumpAndSettle();

    await tester.tap(find.text('إنشاء الدورة'));
    await tester.pumpAndSettle();

    expect(created, isNotNull);
    expect(created!['contentDomain'], 'language_learning');
    expect(created!['learningProfile'], {
      'kind': 'language',
      'instructionLocales': ['ar'],
      'targetLocales': ['de'],
      'bridgeLocales': ['en'],
      'visibleLanguages': ['ar', 'de'],
      'showBridgeLanguage': false,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders academy courses and their statuses', (tester) async {
    await tester.pumpWidget(page(() async => [
          {
            'id': 'python-basics',
            'title': {'ar': 'أساسيات بايثون', 'en': 'Python Basics'},
            'status': 'published',
          },
        ]));
    await tester.pumpAndSettle();

    expect(find.text('برامج ودورات الأكاديمية'), findsOneWidget);
    expect(find.text('عدد البرامج: 1'), findsOneWidget);
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(find.text('python-basics • published'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('passes the course language profile into academy authoring',
      (tester) async {
    await tester.pumpWidget(page(() async => [
      {
        'id': 'turkish-course',
        'title': {'ar': 'دورة تركية', 'tr': 'Türkçe Kurs'},
        'status': 'draft',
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
    final courseTile = find.ancestor(
      of: find.text('Türkçe Kurs'),
      matching: find.byType(ListTile),
    );
    await tester.tap(courseTile);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();

    expect(find.byType(CourseLevelsPage), findsOneWidget);
    final levelsPage = tester.widget<CourseLevelsPage>(
      find.byType(CourseLevelsPage),
    );
    expect(levelsPage.locales, ['tr', 'en']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a clear empty state when the academy has no courses', (tester) async {
    await tester.pumpWidget(page(() async => []));
    await tester.pumpAndSettle();

    expect(find.text('عدد البرامج: 0'), findsOneWidget);
    expect(find.text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retries course loading after a server failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(() async {
      calls++;
      if (calls == 1) throw Exception('تعذر تحميل البرامج (HTTP 503).');
      return [
        {
          'id': 'accounting-one',
          'title': {'ar': 'المحاسبة 1', 'en': 'Accounting 1'},
          'status': 'draft',
        },
      ];
    }));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل البرامج (HTTP 503).'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('المحاسبة 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
