import 'dart:convert';

import 'package:academiyat_app/screens/instructor/lesson_blocks_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {

  testWidgets('block summaries never fall back to a hidden translation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'hidden-greeting',
              'type': 'heading',
              'text': {'fr': 'Bonjour caché'},
            },
          ]),
          locales: const ['pt-BR'],
          onChanged: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Bonjour caché'), findsNothing);
    expect(find.text('اضغط تحرير لإضافة التفاصيل.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('localized block editor resolves BCP-47 keys case-insensitively',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'portuguese-heading',
              'type': 'heading',
              'text': {'PT-br': 'Título original'},
            },
          ]),
          locales: const ['pt-BR'],
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final field = find.byKey(
      const ValueKey('lesson-block-field-text.pt-BR'),
    );
    expect(field, findsOneWidget);
    expect(tester.widget<TextField>(field).controller?.text, 'Título original');
    await tester.enterText(field, 'Novo título');
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final textMap = (jsonDecode(changed!) as List).single['text'] as Map;
    expect(textMap['PT-br'], 'Novo título');
    expect(textMap.containsKey('pt-BR'), isFalse);
    expect(tester.takeException(), isNull);
  });



  testWidgets('edits Turkish lesson text and preserves other locales',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'turkish-intro',
              'type': 'text',
              'text': {
                'ar': 'النص العربي',
                'en': 'English text',
              },
            },
          ]),
          onChanged: (value) => changed = value,
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final turkishField = find.byKey(
      const ValueKey('lesson-block-field-text.tr'),
    );
    expect(turkishField, findsOneWidget);
    await tester.enterText(turkishField, 'Türkçe ders metni');
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final block = (jsonDecode(changed!) as List).single;
    expect(block['text']['ar'], 'النص العربي');
    expect(block['text']['tr'], 'Türkçe ders metni');
    expect(block['text']['en'], 'English text');
    expect(tester.takeException(), isNull);
  });

  testWidgets('accepts additional locale codes from the language profile',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {'id': 'greeting', 'type': 'heading', 'text': {'ar': 'مرحباً'}},
          ]),
          locales: const ['ar', 'tr', 'en', 'fr'],
          onChanged: (_) {},
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('lesson-block-field-text.fr')),
      findsOneWidget,
    );
    expect(find.text('النص بالفرنسية'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('edits localized text through structured fields', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'intro',
              'type': 'text',
              'text': {'ar': 'النص القديم', 'en': 'Old text'},
            },
          ]),
          onChanged: (value) => changed = value,
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('lesson-block-field-text.ar')),
      'النص الجديد',
    );
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final blocks = jsonDecode(changed!) as List;
    expect(blocks.single['text']['ar'], 'النص الجديد');
    expect(blocks.single['text']['en'], 'Old text');
    expect(tester.takeException(), isNull);
  });

  testWidgets('reorders and removes blocks without losing their data', (tester) async {
    String? changed;
    final initial = jsonEncode([
      {'id': 'first', 'type': 'heading', 'text': {'ar': 'الأول'}},
      {'id': 'second', 'type': 'callout', 'text': {'ar': 'الثاني'}},
    ]);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: initial,
          onChanged: (value) => changed = value,
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('نقل إلى الأسفل'));
    await tester.pumpAndSettle();
    var blocks = jsonDecode(changed!) as List;
    expect(blocks.first['id'], 'second');
    expect(blocks.last['id'], 'first');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: changed!,
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف الكتلة'));
    await tester.pumpAndSettle();
    blocks = jsonDecode(changed!) as List;
    expect(blocks, hasLength(1));
    expect(blocks.single['id'], 'first');
    expect(tester.takeException(), isNull);
  });

  testWidgets('edits structured experiment fields and parses materials and steps JSON',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'lab-1',
              'type': 'experiment',
              'title': {'ar': 'تجربة الماء'},
              'subject': 'chemistry',
              'objective': {'ar': 'ملاحظة التبخر'},
              'materials': [],
              'steps': [],
              'safetyNotes': {'ar': 'لا تلمس السطح الساخن'},
              'expectedResult': {'ar': 'يتحول الماء إلى بخار'},
              'mediaAssetId': '',
              'mediaKind': 'video',
            },
          ]),
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تجربة / مختبر علمي'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final titleField = find.byKey(const ValueKey('lesson-block-field-title.ar'));
    await tester.ensureVisible(titleField);
    await tester.enterText(titleField, 'تجربة التبخر');
    final materialsField = find.byKey(const ValueKey('lesson-block-field-materials'));
    await tester.ensureVisible(materialsField);
    await tester.enterText(materialsField,
        '[{"id":"glass","name":{"ar":"كأس زجاجي"}},{"id":"water","name":{"ar":"ماء"}}]');
    final stepsField = find.byKey(const ValueKey('lesson-block-field-steps'));
    await tester.ensureVisible(stepsField);
    await tester.enterText(stepsField,
        '[{"id":"step-1","instruction":{"ar":"ضع الماء في الكأس"}},{"id":"step-2","instruction":{"ar":"راقب التبخر"}}]');
    final simulationField =
        find.byKey(const ValueKey('lesson-block-field-simulation.kind'));
    await tester.ensureVisible(simulationField);
    await tester.tap(simulationField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('مختبر قانون أوم'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    expect(experiment['title']['ar'], 'تجربة التبخر');
    expect(experiment['materials'], hasLength(2));
    expect(experiment['steps'], hasLength(2));
    expect(experiment['simulation']['kind'], 'ohms_law');
    expect(experiment['safetyNotes']['ar'], 'لا تلمس السطح الساخن');
    expect(tester.takeException(), isNull);
  });

  testWidgets('retains an advanced JSON editor for complex blocks', (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {'id': 'quiz', 'type': 'quiz_ref', 'assessmentId': 'assessment-1'},
          ]),
          onChanged: (value) => changed = value,
        ),
      ),
    ));

    expect(find.text('اختبار مرتبط'), findsOneWidget);
    await tester.tap(find.text('تحرير JSON المتقدم'));
    await tester.pumpAndSettle();
    expect(find.text('تحرير متقدم لمحتوى الدرس'), findsOneWidget);
    expect(changed, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('clearing the optional simulation selector removes its JSON node',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'lab-ph',
              'type': 'experiment',
              'title': {'ar': 'مختبر كيمياء'},
              'subject': 'chemistry',
              'objective': {'ar': 'قياس الأس الهيدروجيني'},
              'materials': [],
              'steps': [],
              'simulation': {'kind': 'ph_scale'},
            },
          ]),
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final simulationField =
        find.byKey(const ValueKey('lesson-block-field-simulation.kind'));
    await tester.ensureVisible(simulationField);
    await tester.tap(simulationField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('بدون محاكاة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    expect(experiment.containsKey('simulation'), isFalse);
    expect(tester.takeException(), isNull);
  });

}
