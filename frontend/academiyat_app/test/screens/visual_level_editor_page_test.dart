import 'dart:async';
import 'package:academiyat_app/screens/instructor/visual_level_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openVisualEditor(
  WidgetTester tester, {
  required VisualLevelLoader loadLevel,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: VisualLevelEditorPage(
      academyId: 'academy-1',
      courseId: 'course-1',
      levelId: 'level-1',
      loadLevel: loadLevel,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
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
