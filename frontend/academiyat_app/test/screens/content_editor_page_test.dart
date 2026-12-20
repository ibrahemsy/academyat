import 'dart:async';
import 'package:academiyat_app/screens/instructor/content_editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openEditor(
  WidgetTester tester, {
  required ContentLevelLoader loadLevel,
  ContentLevelSaver? saveLevel,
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
                saveLevel: saveLevel,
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
  testWidgets('rejects invalid JSON without calling the save operation',
      (tester) async {
    var saves = 0;
    await _openEditor(
      tester,
      loadLevel: () async => {
        'id': 'level-1',
        'title': {'ar': 'مستوى تجريبي', 'en': 'Demo level'},
        'version': 2,
        'units': <Object>[],
      },
      saveLevel: (document, version) async {
        saves++;
        return {...document, 'version': version + 1};
      },
    );
    // The second field is the raw JSON editor.
    await tester.enterText(find.byType(TextField).at(1), '{invalid json');
    await tester.scrollUntilVisible(
      find.text('حفظ التعديلات'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(saves, 0);
    expect(find.textContaining('صيغة JSON غير صحيحة'), findsOneWidget);
    expect(find.text('تم حفظ المستوى بنجاح.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves edited document with current version and updates editor',
      (tester) async {
    Map<String, dynamic>? savedPayload;
    int? savedVersion;
    await _openEditor(
      tester,
      loadLevel: () async => {
        'id': 'level-1',
        'title': {'ar': 'قديم', 'en': 'Old'},
        'version': 7,
        'units': <Object>[],
      },
      saveLevel: (document, version) async {
        savedPayload = document;
        savedVersion = version;
        return {...document, 'version': 8};
      },
    );
    await tester.enterText(find.byType(TextField).at(0), 'عنوان جديد');
    await tester.scrollUntilVisible(
      find.text('حفظ التعديلات'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(savedVersion, 7);
    expect(savedPayload?['title'], {'ar': 'عنوان جديد', 'en': 'Old'});
    expect(find.text('تم حفظ المستوى بنجاح.'), findsOneWidget);
    expect(find.textContaining('"version": 8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows save failure and allows a successful retry',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => ContentEditorPage(
              academyId: 'academy-1',
              courseId: 'course-1',
              levelId: 'level-1',
              loadLevel: () async => {
                'id': 'level-1',
                'title': {'ar': 'تجريبي', 'en': 'Demo'},
                'version': 1,
                'units': <Object>[],
              },
              saveLevel: (document, version) async {
                attempts++;
                if (attempts == 1) throw Exception('فشل الحفظ مؤقتاً.');
                return {...document, 'version': version + 1};
              },
            )),
          ),
          child: const Text('open-editor'),
        ),
      )),
    ));
    await tester.tap(find.text('open-editor'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('حفظ التعديلات'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(find.text('فشل الحفظ مؤقتاً.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('حفظ التعديلات'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ التعديلات'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('تم حفظ المستوى بنجاح.'), findsOneWidget);
    expect(find.text('فشل الحفظ مؤقتاً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });


  testWidgets('does not update disposed editor when a pending load completes',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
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
                  loadLevel: () => pending.future,
                ),
              ),
            ),
            child: const Text('open-editor'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open-editor'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.pageBack();
    await tester.pumpAndSettle();
    pending.complete({
      'id': 'level-1',
      'title': {'ar': 'بعد الإغلاق'},
      'version': 1,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('open-editor'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
