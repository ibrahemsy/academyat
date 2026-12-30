import 'package:academiyat_app/screens/admin/academy_courses_page.dart';
import 'package:academiyat_app/screens/catalogue/course_levels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';


Future<void> _selectCustomLocale(
  WidgetTester tester, {
  required String dropdownKey,
  required String fieldKey,
  required String localeCode,
}) async {
  await tester.tap(find.byKey(ValueKey(dropdownKey)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('أخرى — أدخل رمز BCP-47').last);
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(ValueKey(fieldKey)), localeCode);
}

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

    await tester.ensureVisible(
      find.byKey(const ValueKey('course-title-locale-de')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-title-locale-de')),
      'Deutsch lernen',
    );
    await tester.ensureVisible(find.text('إنشاء الدورة'));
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


  testWidgets('creates a language course with custom BCP-47 locale codes',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? createdCourse;
    await tester.pumpWidget(MaterialApp(
      home: AcademyCoursesPage(
        academyId: 'academy-1',
        loadCourses: () async => [],
        createCourse: (course) async {
          createdCourse = course;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'global-language-course');
    await tester.enterText(find.byType(TextField).at(1), 'دورة اللغات العالمية');
    await tester.enterText(find.byType(TextField).at(2), 'Global language course');

    await tester.tap(find.byKey(const ValueKey('course-language-profile-toggle')));
    await tester.pumpAndSettle();

    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-instruction-locale',
      fieldKey: 'course-instruction-locale-custom',
      localeCode: 'ar-SA',
    );
    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-target-locale',
      fieldKey: 'course-target-locale-custom',
      localeCode: 'pt-BR',
    );
    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-bridge-locale',
      fieldKey: 'course-bridge-locale-custom',
      localeCode: 'zh-Hans-CN',
    );

    await tester.ensureVisible(
      find.byKey(const ValueKey('course-title-locale-ar-SA')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-title-locale-ar-SA')),
      'Curso global',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('course-title-locale-pt-BR')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-title-locale-pt-BR')),
      'Curso de idiomas',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('course-title-locale-zh-Hans-CN')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-title-locale-zh-Hans-CN')),
      '全球语言课程',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('course-description-locale-pt-BR')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('course-description-locale-pt-BR')),
      'Curso multilíngue para estudantes.',
    );

    await tester.ensureVisible(find.text('إنشاء الدورة'));
    await tester.tap(find.text('إنشاء الدورة'));
    await tester.pumpAndSettle();

    expect(createdCourse, isNotNull);
    expect(createdCourse!['contentDomain'], 'language_learning');
    final profile = createdCourse!['learningProfile'] as Map;
    expect(profile['instructionLocales'], ['ar-SA']);
    expect(profile['targetLocales'], ['pt-BR']);
    expect(profile['bridgeLocales'], ['zh-Hans-CN']);
    expect(profile['visibleLanguages'], ['ar-SA', 'pt-BR', 'zh-Hans-CN']);
    expect(profile['showBridgeLanguage'], isTrue);
    final titles = createdCourse!['title'] as Map;
    expect(titles['ar-SA'], 'Curso global');
    expect(titles['pt-BR'], 'Curso de idiomas');
    expect(titles['zh-Hans-CN'], '全球语言课程');
    final descriptions = createdCourse!['description'] as Map;
    expect(descriptions['pt-BR'], 'Curso multilíngue para estudantes.');
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not request duplicate title for case-variant base locale',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: AcademyCoursesPage(
        academyId: 'academy-1',
        loadCourses: () async => [],
        createCourse: (_) async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'case-locale-course');
    await tester.enterText(find.byType(TextField).at(1), 'دورة اختبار');
    await tester.enterText(find.byType(TextField).at(2), 'Case locale test');
    await tester.tap(find.byKey(const ValueKey('course-language-profile-toggle')));
    await tester.pumpAndSettle();

    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-instruction-locale',
      fieldKey: 'course-instruction-locale-custom',
      localeCode: 'AR',
    );

    expect(find.byKey(const ValueKey('course-title-locale-AR')), findsNothing);
    expect(find.byKey(const ValueKey('course-title-locale-tr')), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects malformed custom BCP-47 locale codes before creation',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var createCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: AcademyCoursesPage(
        academyId: 'academy-1',
        loadCourses: () async => [],
        createCourse: (_) async {
          createCalls++;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'bad-locale-course');
    await tester.enterText(find.byType(TextField).at(1), 'دورة اختبارية');
    await tester.enterText(find.byType(TextField).at(2), 'Locale test course');
    await tester.tap(find.byKey(const ValueKey('course-language-profile-toggle')));
    await tester.pumpAndSettle();

    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-instruction-locale',
      fieldKey: 'course-instruction-locale-custom',
      localeCode: 'he-',
    );
    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-target-locale',
      fieldKey: 'course-target-locale-custom',
      localeCode: 'pt-BR',
    );
    await _selectCustomLocale(
      tester,
      dropdownKey: 'course-bridge-locale',
      fieldKey: 'course-bridge-locale-custom',
      localeCode: 'ja',
    );

    await tester.ensureVisible(find.text('إنشاء الدورة'));
    await tester.tap(find.text('إنشاء الدورة'));
    await tester.pumpAndSettle();

    expect(createCalls, 0);
    expect(
      find.text('أدخل رموز لغات صحيحة بصيغة BCP-47، مثل he أو pt-BR.'),
      findsOneWidget,
    );
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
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
