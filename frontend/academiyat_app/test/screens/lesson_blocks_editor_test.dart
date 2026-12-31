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

  testWidgets('edits structured experiment fields and repeatable materials and steps',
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

    final addMaterial = find.byKey(
      const ValueKey('lesson-block-repeatable-add-material'),
    );
    await tester.ensureVisible(addMaterial);
    await tester.tap(addMaterial);
    await tester.pumpAndSettle();
    await tester.ensureVisible(addMaterial);
    await tester.pumpAndSettle();
    await tester.tap(addMaterial);
    await tester.pumpAndSettle();

    final glassName = find.byKey(
      const ValueKey('lesson-block-repeatable-material-name-material-1'),
    );
    await tester.ensureVisible(glassName);
    await tester.enterText(glassName, 'كأس زجاجي');
    final glassQuantity = find.byKey(
      const ValueKey('lesson-block-repeatable-material-quantity-material-1'),
    );
    await tester.ensureVisible(glassQuantity);
    await tester.enterText(glassQuantity, 'كأس واحد');

    final waterName = find.byKey(
      const ValueKey('lesson-block-repeatable-material-name-material-2'),
    );
    await tester.ensureVisible(waterName);
    await tester.enterText(waterName, 'ماء');

    final addStep = find.byKey(
      const ValueKey('lesson-block-repeatable-add-step'),
    );
    await tester.ensureVisible(addStep);
    await tester.tap(addStep);
    await tester.pumpAndSettle();
    await tester.ensureVisible(addStep);
    await tester.pumpAndSettle();
    await tester.tap(addStep);
    await tester.pumpAndSettle();

    final firstInstruction = find.byKey(
      const ValueKey('lesson-block-repeatable-step-instruction-step-1'),
    );
    await tester.ensureVisible(firstInstruction);
    await tester.enterText(firstInstruction, 'ضع الماء في الكأس');
    final firstHint = find.byKey(
      const ValueKey('lesson-block-repeatable-step-hint-step-1'),
    );
    await tester.ensureVisible(firstHint);
    await tester.enterText(firstHint, 'استخدم كأساً نظيفاً');

    final secondInstruction = find.byKey(
      const ValueKey('lesson-block-repeatable-step-instruction-step-2'),
    );
    await tester.ensureVisible(secondInstruction);
    await tester.enterText(secondInstruction, 'راقب التبخر');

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
    expect(experiment['materials'][0]['id'], 'material-1');
    expect(experiment['materials'][0]['name']['ar'], 'كأس زجاجي');
    expect(experiment['materials'][0]['quantity']['ar'], 'كأس واحد');
    expect(experiment['materials'][1]['name']['ar'], 'ماء');
    expect(experiment['steps'], hasLength(2));
    expect(experiment['steps'][0]['instruction']['ar'], 'ضع الماء في الكأس');
    expect(experiment['steps'][0]['hint']['ar'], 'استخدم كأساً نظيفاً');
    expect(experiment['steps'][0]['order'], 0);
    expect(experiment['steps'][1]['instruction']['ar'], 'راقب التبخر');
    expect(experiment['steps'][1]['order'], 1);
    expect(experiment['simulation']['kind'], 'ohms_law');
    expect(experiment['safetyNotes']['ar'], 'لا تلمس السطح الساخن');
    expect(tester.takeException(), isNull);
  });

  testWidgets('edits experiment materials and steps in every configured locale',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'lab-multilingual',
              'type': 'experiment',
              'title': {'ar': 'تجربة متعددة اللغات'},
              'subject': 'chemistry',
              'materials': [],
              'steps': [],
            },
          ]),
          locales: const ['ar', 'tr', 'en'],
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final addMaterial = find.byKey(
      const ValueKey('lesson-block-repeatable-add-material'),
    );
    await tester.ensureVisible(addMaterial);
    await tester.tap(addMaterial);
    await tester.pumpAndSettle();

    final materialArabic = find.byKey(
      const ValueKey('lesson-block-repeatable-material-name-material-1'),
    );
    final materialTurkish = find.byKey(
      const ValueKey('lesson-block-repeatable-material-name-material-1-tr'),
    );
    final materialEnglish = find.byKey(
      const ValueKey('lesson-block-repeatable-material-name-material-1-en'),
    );
    await tester.ensureVisible(materialArabic);
    await tester.enterText(materialArabic, 'ماء');
    await tester.ensureVisible(materialTurkish);
    await tester.enterText(materialTurkish, 'Su');
    await tester.ensureVisible(materialEnglish);
    await tester.enterText(materialEnglish, 'Water');

    final addStep = find.byKey(
      const ValueKey('lesson-block-repeatable-add-step'),
    );
    await tester.ensureVisible(addStep);
    await tester.tap(addStep);
    await tester.pumpAndSettle();

    final stepArabic = find.byKey(
      const ValueKey('lesson-block-repeatable-step-instruction-step-1'),
    );
    final stepTurkish = find.byKey(
      const ValueKey('lesson-block-repeatable-step-instruction-step-1-tr'),
    );
    final stepEnglish = find.byKey(
      const ValueKey('lesson-block-repeatable-step-instruction-step-1-en'),
    );
    await tester.ensureVisible(stepArabic);
    await tester.enterText(stepArabic, 'أضف الماء إلى الكأس');
    await tester.ensureVisible(stepTurkish);
    await tester.enterText(stepTurkish, 'Suyu bardağa ekleyin');
    await tester.ensureVisible(stepEnglish);
    await tester.enterText(stepEnglish, 'Add water to the glass');

    final save = find.text('حفظ التعديل');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    expect(experiment['materials'].single['name']['ar'], 'ماء');
    expect(experiment['materials'].single['name']['tr'], 'Su');
    expect(experiment['materials'].single['name']['en'], 'Water');
    expect(experiment['steps'].single['instruction']['ar'], 'أضف الماء إلى الكأس');
    expect(experiment['steps'].single['instruction']['tr'], 'Suyu bardağa ekleyin');
    expect(experiment['steps'].single['instruction']['en'], 'Add water to the glass');
    expect(tester.takeException(), isNull);
  });

  testWidgets('removes a material and reorders repeatable experiment steps',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'lab-repeatable',
              'type': 'experiment',
              'title': {'ar': 'تجربة ترتيب الخطوات'},
              'subject': 'physics',
              'objective': {'ar': 'اختبار ترتيب الإجراء'},
              'materials': [
                {'id': 'glass', 'name': {'ar': 'كأس'}},
                {'id': 'water', 'name': {'ar': 'ماء'}},
              ],
              'steps': [
                {'id': 'step-1', 'instruction': {'ar': 'الخطوة الأولى'}, 'order': 0},
                {'id': 'step-2', 'instruction': {'ar': 'الخطوة الثانية'}, 'order': 1},
              ],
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

    final removeGlass = find.byKey(
      const ValueKey('lesson-block-repeatable-remove-material-glass'),
    );
    await tester.ensureVisible(removeGlass);
    await tester.tap(removeGlass);
    await tester.pumpAndSettle();

    final moveFirstDown = find.byKey(
      const ValueKey('lesson-block-repeatable-down-step-step-1'),
    );
    await tester.ensureVisible(moveFirstDown);
    await tester.tap(moveFirstDown);
    await tester.pumpAndSettle();

    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    expect(experiment['materials'], hasLength(1));
    expect(experiment['materials'].single['id'], 'water');
    expect(experiment['steps'][0]['id'], 'step-2');
    expect(experiment['steps'][0]['order'], 0);
    expect(experiment['steps'][1]['id'], 'step-1');
    expect(experiment['steps'][1]['order'], 1);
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

  testWidgets(
      'preserves legacy single-language material and step text when translating',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'legacy-localized-lab',
              'type': 'experiment',
              'title': {'ar': 'تجربة قديمة'},
              'subject': 'chemistry',
              'materials': [
                {
                  'id': 'legacy-material',
                  'name': 'ماء',
                  'quantity': 'كوب واحد',
                },
              ],
              'steps': [
                {
                  'id': 'legacy-step',
                  'instruction': 'أضف الماء إلى الكأس',
                  'hint': 'ببطء',
                  'order': 0,
                },
              ],
            },
          ]),
          locales: const ['ar', 'tr', 'en'],
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final materialEnglish = find.byKey(const ValueKey(
      'lesson-block-repeatable-material-name-legacy-material-en',
    ));
    await tester.ensureVisible(materialEnglish);
    await tester.enterText(materialEnglish, 'Water');

    final stepTurkish = find.byKey(const ValueKey(
      'lesson-block-repeatable-step-instruction-legacy-step-tr',
    ));
    await tester.ensureVisible(stepTurkish);
    await tester.enterText(stepTurkish, 'Suyu bardağa ekleyin');

    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    expect(experiment['materials'].single['name']['ar'], 'ماء');
    expect(experiment['materials'].single['name']['en'], 'Water');
    expect(experiment['materials'].single['quantity'], 'كوب واحد');
    expect(experiment['steps'].single['instruction']['ar'], 'أضف الماء إلى الكأس');
    expect(
      experiment['steps'].single['instruction']['tr'],
      'Suyu bardağa ekleyin',
    );
    expect(experiment['steps'].single['hint'], 'ببطء');
    expect(tester.takeException(), isNull);
  });


  testWidgets(
      'preserves existing BCP-47 key casing in repeatable experiment fields',
      (tester) async {
    String? changed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LessonBlocksEditor(
          value: jsonEncode([
            {
              'id': 'bcp47-lab',
              'type': 'experiment',
              'title': {'ar': 'تجربة لغوية'},
              'subject': 'chemistry',
              'materials': [
                {
                  'id': 'beaker',
                  'name': {'ar': 'كأس', 'PT-br': 'Copo'},
                },
              ],
              'steps': [
                {
                  'id': 'procedure',
                  'instruction': {'ar': 'أضف الماء', 'PT-br': 'Adicione água'},
                  'order': 0,
                },
              ],
            },
          ]),
          locales: const ['ar', 'pt-BR'],
          onChanged: (value) => changed = value,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('lesson-block-action-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحرير الكتلة'));
    await tester.pumpAndSettle();

    final materialPortuguese = find.byKey(const ValueKey(
      'lesson-block-repeatable-material-name-beaker-pt-BR',
    ));
    await tester.ensureVisible(materialPortuguese);
    expect(
      tester.widget<TextFormField>(materialPortuguese).initialValue,
      'Copo',
    );
    await tester.enterText(materialPortuguese, 'Recipiente');

    final stepPortuguese = find.byKey(const ValueKey(
      'lesson-block-repeatable-step-instruction-procedure-pt-BR',
    ));
    await tester.ensureVisible(stepPortuguese);
    expect(
      tester.widget<TextFormField>(stepPortuguese).initialValue,
      'Adicione água',
    );
    await tester.enterText(stepPortuguese, 'Adicione água limpa');

    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    final experiment = (jsonDecode(changed!) as List).single;
    final materialName = experiment['materials'].single['name'] as Map;
    expect(materialName['PT-br'], 'Recipiente');
    expect(materialName.containsKey('pt-BR'), isFalse);

    final instruction = experiment['steps'].single['instruction'] as Map;
    expect(instruction['PT-br'], 'Adicione água limpa');
    expect(instruction.containsKey('pt-BR'), isFalse);
    expect(tester.takeException(), isNull);
  });


}
