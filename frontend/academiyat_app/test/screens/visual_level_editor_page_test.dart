import 'dart:async';
import 'package:academiyat_app/screens/instructor/visual_level_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openVisualEditor(
  WidgetTester tester, {
  required VisualLevelLoader loadLevel,
  VisualLevelSaver? saveLevel,
  List<String> locales = const ['ar', 'tr', 'en'],
}) async {
  await tester.pumpWidget(MaterialApp(
    home: VisualLevelEditorPage(
      academyId: 'academy-1',
      courseId: 'course-1',
      levelId: 'level-1',
      loadLevel: loadLevel,
      saveLevel: saveLevel,
      locales: locales,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {

  testWidgets('visual editor does not display titles from hidden locales',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(
      tester,
      locales: const ['pt-BR'],
      loadLevel: () async => {
        'id': 'level-hidden-title',
        'title': {
          'ar': 'عنوان عربي مخفي',
          'en': 'Hidden English title',
        },
        'version': 1,
        'units': [
          {
            'id': 'unit-hidden-title',
            'title': {
              'ar': 'وحدة عربية مخفية',
              'en': 'Hidden English unit',
            },
            'lessons': [
              {
                'id': 'lesson-hidden-title',
                'title': {
                  'ar': 'درس عربي مخفي',
                  'en': 'Hidden English lesson',
                },
                'content': {'blocks': []},
              },
            ],
          },
        ],
      },
    );

    expect(find.text('عنوان عربي مخفي'), findsNothing);
    expect(find.text('Hidden English title'), findsNothing);
    expect(find.text('وحدة عربية مخفية'), findsNothing);
    expect(find.text('Hidden English unit'), findsNothing);
    expect(find.text('درس عربي مخفي'), findsNothing);
    expect(find.text('Hidden English lesson'), findsNothing);

    final levelTitleField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'عنوان المستوى',
      ),
    );
    final unitTitleField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'عنوان الوحدة',
      ),
    );
    final lessonTitleField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'عنوان الدرس',
      ),
    );
    expect(levelTitleField.controller?.text, 'level-1');
    expect(unitTitleField.controller?.text, 'unit-hidden-title');
    expect(lessonTitleField.controller?.text, 'lesson-hidden-title');
    expect(tester.takeException(), isNull);
  });



  testWidgets('edits titles in every visible locale without rendering hidden translations',
      (tester) async {
    tester.view.physicalSize = const Size(1800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(
      tester,
      locales: const ['ar', 'tr', 'en', 'pt-BR'],
      loadLevel: () async => {
        'id': 'level-1',
        'title': {
          'ar': 'أساسيات الحاسوب',
          'tr': 'Bilgisayar temelleri',
          'en': 'Computer basics',
          'pt-BR': 'Fundamentos do computador',
          'fr': 'Titre du niveau masqué',
        },
        'version': 1,
        'units': [
          {
            'id': 'unit-1',
            'title': {
              'ar': 'مقدمة',
              'tr': 'Giriş',
              'en': 'Introduction',
              'PT-br': 'Introdução',
              'fr': 'Unité masquée',
            },
            'lessons': [
              {
                'id': 'lesson-1',
                'title': {
                  'ar': 'ما هو الحاسوب؟',
                  'tr': 'Bilgisayar nedir?',
                  'en': 'What is a computer?',
                  'pt-BR': 'O que é um computador?',
                  'fr': 'Leçon masquée',
                },
                'content': {'blocks': []},
              },
            ],
          },
        ],
      },
    );

    TextField field(String key) => tester.widget<TextField>(find.byKey(ValueKey(key)));

    expect(field('level-title-locale-tr').controller?.text, 'Bilgisayar temelleri');
    expect(field('level-title-locale-en').controller?.text, 'Computer basics');
    expect(field('level-title-locale-pt-BR').controller?.text, 'Fundamentos do computador');
    expect(
      field('unit-title-locale-unit-1-pt-BR').controller?.text,
      'Introdução',
    );
    expect(
      field('lesson-title-locale-lesson-1-pt-BR').controller?.text,
      'O que é um computador?',
    );

    await tester.enterText(
      find.byKey(const ValueKey('level-title-locale-pt-BR')),
      'Fundamentos de informática',
    );
    expect(
      field('level-title-locale-pt-BR').controller?.text,
      'Fundamentos de informática',
    );
    expect(find.text('Titre du niveau masqué'), findsNothing);
    expect(find.text('Unité masquée'), findsNothing);
    expect(find.text('Leçon masquée'), findsNothing);
    expect(tester.takeException(), isNull);
  });



  testWidgets('educator can author multilingual prompts and answer choices',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'مستوى متعدد اللغات', 'en': 'Multilingual level'},
      'version': 1,
      'units': <Object>[],
    });

    await tester.tap(find.text('اختبار'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('assessment-id-field')),
      'assessment-localized',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-title-field')),
      'اختبار متعدد اللغات',
    );
    await tester.tap(find.byKey(const ValueKey('assessment-add-question')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-prompt')),
      'ما معنى كلمة مرحباً؟',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-prompt-tr')),
      'Merhaba ne anlama gelir?',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-prompt-en')),
      'What does hello mean?',
    );

    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-options')),
      'option_a|وداعاً\noption_b|أهلاً',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-options-tr')),
      'option_a|Hoşça kal\noption_b|Selam',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-options-en')),
      'option_a|Goodbye\noption_b|Welcome',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-correct-options')),
      'option_b',
    );
    await tester.tap(find.text('حفظ السؤال'));
    await tester.pumpAndSettle();

    expect(find.text('ما معنى كلمة مرحباً؟'), findsOneWidget);
    await tester.tap(find.byTooltip('تحرير السؤال').first);
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(
        find.byKey(const ValueKey('assessment-question-prompt-tr')),
      ).controller!.text,
      'Merhaba ne anlama gelir?',
    );
    expect(
      tester.widget<TextField>(
        find.byKey(const ValueKey('assessment-question-prompt-en')),
      ).controller!.text,
      'What does hello mean?',
    );
    expect(
      tester.widget<TextField>(
        find.byKey(const ValueKey('assessment-question-options-tr')),
      ).controller!.text,
      'option_a|Hoşça kal\noption_b|Selam',
    );
    expect(
      tester.widget<TextField>(
        find.byKey(const ValueKey('assessment-question-options-en')),
      ).controller!.text,
      'option_a|Goodbye\noption_b|Welcome',
    );
    expect(tester.takeException(), isNull);
  });


  testWidgets('passes configured languages through to the lesson block editor',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(
      tester,
      locales: const ['ar', 'tr', 'en', 'fr'],
      loadLevel: () async => {
        'id': 'level-1',
        'title': {'ar': 'مستوى متعدد اللغات', 'en': 'Multilingual level'},
        'version': 1,
        'units': [
          {
            'id': 'unit-1',
            'title': {'ar': 'الوحدة الأولى', 'en': 'Unit one'},
            'lessons': [
              {
                'id': 'lesson-1',
                'title': {'ar': 'درس متعدد اللغات', 'en': 'Multilingual lesson'},
                'content': {
                  'blocks': [
                    {
                      'id': 'text-1',
                      'type': 'text',
                      'text': {'ar': 'النص العربي'},
                    },
                  ],
                },
              },
            ],
          },
        ],
      },
    );

    final lessonContent = find.text('محتوى الدرس (1 كتلة)');
    await tester.ensureVisible(lessonContent);
    await tester.tap(lessonContent);
    await tester.pumpAndSettle();

    final blockMenu = find.byKey(
      const ValueKey('lesson-block-action-menu-0'),
    );
    await tester.ensureVisible(blockMenu);
    await tester.tap(blockMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('lesson-block-field-text.fr')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });


  testWidgets('educator can mark an assessment question as optional',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'مستوى الاختبارات', 'en': 'Assessment level'},
      'version': 1,
      'units': <Object>[],
    });

    await tester.tap(find.text('اختبار'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('assessment-id-field')),
      'assessment-required',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-title-field')),
      'اختبار قواعد الإلزام',
    );

    await tester.tap(find.byKey(const ValueKey('assessment-add-question')));
    await tester.pumpAndSettle();

    final requiredToggle = find.byKey(
      const ValueKey('assessment-question-required'),
    );
    expect(tester.widget<SwitchListTile>(requiredToggle).value, isTrue);
    await tester.tap(requiredToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(requiredToggle).value, isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-prompt')),
      'سؤال اختياري للمتعلم',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-correct-options')),
      'option_a',
    );
    await tester.tap(find.text('حفظ السؤال'));
    await tester.pumpAndSettle();

    expect(find.textContaining('• اختياري •'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });



  testWidgets('educator can mark an assessment question as optional',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openVisualEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'مستوى الاختبارات', 'en': 'Assessment level'},
      'version': 1,
      'units': <Object>[],
    });

    await tester.tap(find.text('اختبار'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('assessment-id-field')),
      'assessment-required',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-title-field')),
      'اختبار قواعد الإلزام',
    );

    await tester.tap(find.byKey(const ValueKey('assessment-add-question')));
    await tester.pumpAndSettle();

    final requiredToggle = find.byKey(
      const ValueKey('assessment-question-required'),
    );
    expect(tester.widget<SwitchListTile>(requiredToggle).value, isTrue);
    await tester.tap(requiredToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(requiredToggle).value, isFalse);

    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-prompt')),
      'سؤال اختياري للمتعلم',
    );
    await tester.enterText(
      find.byKey(const ValueKey('assessment-question-correct-options')),
      'option_a',
    );
    await tester.tap(find.text('حفظ السؤال'));
    await tester.pumpAndSettle();

    expect(find.textContaining('• اختياري •'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });


  testWidgets('renders localized level, units and lesson drafts',
      (tester) async {
    await _openVisualEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'أساسيات الحاسوب', 'en': 'Computer basics'},
      'version': 2,
      'units': [
        {
          'id': 'unit-1',
          'title': {'ar': 'مقدمة', 'en': 'Introduction'},
          'lessons': [
            {
              'id': 'lesson-1',
              'title': {'ar': 'ما هو الحاسوب؟', 'en': 'What is a computer?'},
              'mediaId': 'asset-1',
              'content': {
                'blocks': [
                  {
                    'id': 'intro-text',
                    'type': 'text',
                    'text': {'ar': 'مقدمة الدرس', 'tr': 'Ders girişi'},
                  },
                ],
              },
            },
          ],
        },
      ],
    });

    expect(find.text('عنوان المستوى'), findsOneWidget);
    expect(find.text('عنوان الوحدة'), findsOneWidget);
    expect(find.text('رمز الوحدة'), findsOneWidget);
    expect(find.text('عنوان الدرس'), findsOneWidget);
    expect(find.text('mediaId (اختياري)'), findsOneWidget);
    expect(find.text('أساسيات الحاسوب'), findsOneWidget);
    expect(find.text('مقدمة'), findsOneWidget);
    expect(find.text('ما هو الحاسوب؟'), findsOneWidget);
    expect(find.text('asset-1'), findsOneWidget);
    expect(find.text('محتوى الدرس (1 كتلة)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adds a reusable image block to the lesson content document',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _openVisualEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'مستوى المحتوى', 'en': 'Content level'},
      'version': 3,
      'units': [
        {
          'id': 'unit-1',
          'title': {'ar': 'الوحدة الأولى', 'en': 'Unit one'},
          'lessons': [
            {
              'id': 'lesson-1',
              'title': {'ar': 'درس الصور', 'en': 'Image lesson'},
              'content': {'blocks': <Object>[]},
            },
          ],
        },
      ],
    });

    final expansionTitle = find.text('محتوى الدرس (0 كتلة)');
    await tester.tap(expansionTitle);
    await tester.pumpAndSettle();

    final addButton = find.byTooltip('إضافة كتلة محتوى');
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('صورة').last);
    await tester.pumpAndSettle();

    expect(find.text('محتوى الدرس (1 كتلة)'), findsOneWidget);
    expect(find.text('محتوى الدرس (0 كتلة)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows loading error and refresh retries the level',
      (tester) async {
    var attempts = 0;
    await _openVisualEditor(tester, loadLevel: () async {
      attempts++;
      if (attempts == 1) throw Exception('تعذر تحميل المستوى مؤقتاً.');
      return {
        'id': 'level-1',
        'title': {'ar': 'مستوى تجريبي', 'en': 'Demo level'},
        'version': 1,
        'units': <Object>[],
      };
    });

    expect(find.text('تعذر تحميل المستوى مؤقتاً.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('مستوى تجريبي'), findsOneWidget);
    expect(find.text('تعذر تحميل المستوى مؤقتاً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });


  testWidgets('automatically saves lesson edits after typing pauses and advances the level version',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var saveCalls = 0;
    final expectedVersions = <int>[];
    final savedLessonTitles = <String>[];
    final savedBlockTexts = <String>[];

    await _openVisualEditor(
      tester,
      loadLevel: () async => {
        'id': 'level-autosave',
        'title': {'ar': 'مستوى الحفظ التلقائي', 'en': 'Autosave level'},
        'version': 4,
        'units': [
          {
            'id': 'unit-autosave',
            'title': {'ar': 'الوحدة الأولى', 'en': 'First unit'},
            'lessons': [
              {
                'id': 'lesson-autosave',
                'title': {'ar': 'عنوان قبل التعديل', 'en': 'Before edit'},
                'content': {
                  'blocks': [
                    {
                      'id': 'intro-text',
                      'type': 'text',
                      'text': {'ar': 'نص قديم'},
                    },
                  ],
                },
              },
            ],
          },
        ],
      },
      saveLevel: (document, expectedVersion) async {
        saveCalls++;
        expectedVersions.add(expectedVersion);
        final units = document['units'] as List;
        final lessons = (units.single as Map)['lessons'] as List;
        final title = (lessons.single as Map)['title'] as Map;
        savedLessonTitles.add(title['ar'].toString());
        final content = (lessons.single as Map)['content'] as Map;
        final blocks = content['blocks'] as List;
        final blockText = (blocks.single as Map)['text'] as Map;
        savedBlockTexts.add(blockText['ar'].toString());
        return {...document, 'version': expectedVersion + 1};
      },
    );

    final lessonTitleField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == 'عنوان الدرس',
    );
    expect(lessonTitleField, findsOneWidget);

    await tester.enterText(lessonTitleField, 'عنوان الدرس بعد التعديل');
    expect(saveCalls, 0);

    await tester.pump(const Duration(milliseconds: 1700));
    expect(saveCalls, 0, reason: 'autosave must wait until the debounce interval ends');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();

    expect(saveCalls, 1);
    expect(expectedVersions, [4]);
    expect(savedLessonTitles, ['عنوان الدرس بعد التعديل']);

    final lessonContent = find.text('محتوى الدرس (1 كتلة)');
    await tester.ensureVisible(lessonContent);
    await tester.tap(lessonContent);
    await tester.pumpAndSettle();
    final blockMenu = find.byKey(const ValueKey('lesson-block-action-menu-0'));
    await tester.ensureVisible(blockMenu);
    await tester.tap(blockMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();
    final blockTextField = find.byKey(const ValueKey('lesson-block-field-text.ar'));
    await tester.enterText(blockTextField, 'نص محفوظ تلقائياً');
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1850));
    await tester.pumpAndSettle();

    expect(saveCalls, 2);
    expect(expectedVersions, [4, 5]);
    expect(savedLessonTitles, ['عنوان الدرس بعد التعديل', 'عنوان الدرس بعد التعديل']);
    expect(savedBlockTexts, ['نص قديم', 'نص محفوظ تلقائياً']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not mutate disposed draft controllers when a level load completes late',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => VisualLevelEditorPage(
                  academyId: 'academy-1',
                  courseId: 'course-1',
                  levelId: 'level-1',
                  loadLevel: () => pending.future,
                ),
              ),
            ),
            child: const Text('فتح المحرر'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('فتح المحرر'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('محرر مرئي — level-1'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    pending.complete({
      'id': 'level-1',
      'title': {'ar': 'مستوى متأخر', 'en': 'Late level'},
      'version': 1,
      'units': [
        {
          'id': 'unit-1',
          'title': {'ar': 'وحدة', 'en': 'Unit'},
          'lessons': <Object>[],
        },
      ],
    });
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('مستوى متأخر'), findsNothing);
  });
}
