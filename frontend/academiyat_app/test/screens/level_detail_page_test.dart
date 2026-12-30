import 'package:academiyat_app/screens/catalogue/level_detail_page.dart';
import 'package:academiyat_app/screens/catalogue/lesson_content_page.dart';
import 'package:academiyat_app/screens/instructor/visual_level_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('level catalogue selects the first visible language profile',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'academy-locale',
        courseId: 'course-locale',
        levelId: 'level-locale',
        locales: const ['tr', 'en'],
        loadLevel: () async => {
          'title': {'ar': 'المستوى الأول', 'tr': 'Birinci seviye'},
          'units': [
            {
              'id': 'unit-01',
              'title': {'ar': 'الوحدة الأولى', 'tr': 'Birinci ünite'},
              'lessons': [
                {
                  'id': 'lesson-01',
                  'title': {'ar': 'مقدمة الدرس', 'tr': 'Derse giriş'},
                },
              ],
            },
          ],
          'assessments': [
            {
              'id': 'quiz-01',
              'title': {'ar': 'اختبار الوحدة', 'tr': 'Ünite sınavı'},
            },
          ],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Birinci seviye'), findsOneWidget);
    expect(find.text('المستوى الأول'), findsNothing);
    expect(find.text('Birinci ünite'), findsOneWidget);
    await tester.tap(find.text('Birinci ünite'));
    await tester.pumpAndSettle();

    expect(find.text('Derse giriş'), findsOneWidget);
    expect(find.text('Ünite sınavı'), findsOneWidget);
    expect(find.text('مقدمة الدرس'), findsNothing);
    expect(find.text('اختبار الوحدة'), findsNothing);
    expect(tester.takeException(), isNull);
  });



  testWidgets('level visual editor receives the selected custom locale codes',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'academy-locale',
        courseId: 'course-locale',
        levelId: 'level-locale',
        locales: const ['pt-BR', 'ar-SA', 'zh-Hans-CN'],
        loadLevel: () async => {
          'title': {'pt-BR': 'Nível de demonstração'},
          'units': <Object>[],
          'assessments': <Object>[],
        },
        loadVisualLevel: () async => {
          'id': 'level-locale',
          'title': {'pt-BR': 'Nível de demonstração'},
          'version': 1,
          'units': <Object>[],
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('محرر مرئي'));
    await tester.pumpAndSettle();

    final editor = tester.widget<VisualLevelEditorPage>(
      find.byType(VisualLevelEditorPage),
    );
    expect(editor.locales, ['pt-BR', 'ar-SA', 'zh-Hans-CN']);
    expect(find.text('محرر مرئي — level-locale'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('level displays localized units, lessons and assessments',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        levelId: 'level-01',
        locales: const ['ar', 'tr', 'en'],
        loadAssessment: (_) async => {
          'id': 'quiz-01',
          'title': 'اختبار الوحدة الأولى',
          'questions': [
            {
              'id': 'q1',
              'prompt': {
                'ar': 'ما معنى كلمة مرحباً؟',
                'tr': 'Merhaba ne anlama gelir?',
                'en': 'What does hello mean?',
              },
              'type': 'single_choice',
              'options': [
                {
                  'id': 'a',
                  'text': {
                    'ar': 'وداعاً',
                    'tr': 'Hoşça kal',
                    'en': 'Goodbye',
                  },
                },
                {
                  'id': 'b',
                  'text': {
                    'ar': 'أهلاً',
                    'tr': 'Selam',
                    'en': 'Welcome',
                  },
                },
              ],
            },
          ],
        },
        loadLevel: () async => {
          'title': {'ar': 'أساسيات البرمجة'},
          'units': [
            {
              'id': 'unit-01',
              'title': {'ar': 'الوحدة الأولى'},
              'lessons': [
                {
                  'id': 'lesson-01',
                  'title': {'ar': 'مقدمة إلى البرمجة'},
                },
              ],
            },
          ],
          'assessments': [
            {
              'id': 'quiz-01',
              'title': {'ar': 'اختبار الوحدة الأولى'},
            },
          ],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أساسيات البرمجة'), findsOneWidget);
    expect(find.text('الوحدة الأولى'), findsOneWidget);
    await tester.tap(find.text('الوحدة الأولى'));
    await tester.pumpAndSettle();
    expect(find.text('مقدمة إلى البرمجة'), findsOneWidget);
    expect(find.text('الاختبارات'), findsOneWidget);
    expect(find.text('اختبار الوحدة الأولى'), findsOneWidget);
    await tester.tap(find.text('اختبار الوحدة الأولى'));
    await tester.pumpAndSettle();

    expect(find.text('ما معنى كلمة مرحباً؟'), findsOneWidget);
    expect(find.text('Merhaba ne anlama gelir?'), findsOneWidget);
    expect(find.text('What does hello mean?'), findsOneWidget);
    expect(find.text('وداعاً'), findsOneWidget);
    expect(find.text('Hoşça kal'), findsOneWidget);
    expect(find.text('Goodbye'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens and renders lesson content blocks when a lesson is selected',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        levelId: 'level-content',
        locales: const ['ar', 'tr', 'en'],
        loadLevel: () async => {
          'title': {'ar': 'المستوى الأول'},
          'units': [
            {
              'id': 'unit-content',
              'title': {'ar': 'الوحدة الأولى'},
              'lessons': [
                {
                  'id': 'lesson-content',
                  'title': {'ar': 'مفهوم المتغيرات'},
                  'content': {
                    'blocks': [
                      {
                        'id': 'block-heading',
                        'type': 'heading',
                        'text': {'ar': 'ما المتغير؟'}
                      },
                      {
                        'id': 'block-text',
                        'type': 'text',
                        'text': {
                          'ar': 'المتغير اسم يشير إلى قيمة يمكن استخدامها في البرنامج.'
                        }
                      }
                    ]
                  }
                }
              ]
            }
          ],
          'assessments': <Object>[],
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الوحدة الأولى'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مفهوم المتغيرات'));
    await tester.pumpAndSettle();

    expect(find.byType(LessonContentPage), findsOneWidget);
    expect(find.text('ما المتغير؟'), findsOneWidget);
    expect(
      find.text('المتغير اسم يشير إلى قيمة يمكن استخدامها في البرنامج.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty level shows a helpful no-units message',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        levelId: 'empty',
        loadLevel: () async => {
          'title': 'مستوى فارغ',
          'units': [],
          'assessments': [],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مستوى فارغ'), findsOneWidget);
    expect(find.text('لا توجد وحدات في هذا المستوى بعد.'), findsOneWidget);
    expect(find.text('الاختبارات'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('level content retries after a temporary service error',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        levelId: 'level-01',
        loadLevel: () async {
          attempts++;
          if (attempts == 1) throw Exception('تعذر تحميل محتوى المستوى.');
          return {
            'title': 'المحتوى بعد الاستعادة',
            'units': [],
            'assessments': [],
          };
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل محتوى المستوى.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('المحتوى بعد الاستعادة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
