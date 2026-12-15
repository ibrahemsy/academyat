import 'package:academiyat_app/screens/instructor/content_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openEditor(
  WidgetTester tester, {
  required ContentLevelLoader loadLevel,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => ContentEditorPage(
                academyId: 'academy-1',
                courseId: 'course-1',
                levelId: 'level-1',
                loadLevel: loadLevel,
              ),
            ),
          ),
          child: const Text('open-editor'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open-editor'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loads level title and formatted JSON through injected loader',
      (tester) async {
    await _openEditor(tester, loadLevel: () async => {
      'id': 'level-1',
      'title': {'ar': 'مقدمة البرمجة', 'en': 'Programming basics'},
      'version': 3,
      'units': [{'title': 'المتغيرات'}],
    });

    expect(find.text('عنوان المستوى (عربي)'), findsOneWidget);
    expect(find.text('محتوى JSON للمستوى'), findsOneWidget);
    expect(find.text('مقدمة البرمجة'), findsOneWidget);
    expect(find.textContaining('"version": 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows load failure and refresh retries without losing screen',
      (tester) async {
    var attempts = 0;
    await _openEditor(tester, loadLevel: () async {
      attempts++;
      if (attempts == 1) throw Exception('تعذر التحميل مؤقتاً.');
      return {
        'id': 'level-1',
        'title': {'ar': 'مستوى تجريبي', 'en': 'Demo level'},
        'version': 1,
        'units': <Object>[],
      };
    });

    expect(find.text('تعذر التحميل مؤقتاً.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('مستوى تجريبي'), findsOneWidget);
    expect(find.text('تعذر التحميل مؤقتاً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
