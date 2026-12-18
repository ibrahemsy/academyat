import 'dart:async';
import 'package:academiyat_app/screens/admin/create_level_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openCreateLevel(
  WidgetTester tester, {
  required CreateLevelAction createLevel,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => CreateLevelPage(
                academyId: 'technology',
                courseId: 'flutter',
                createLevel: createLevel,
              ),
            ),
          ),
          child: const Text('open-level'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open-level'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('level creation requires both identifier and title',
      (tester) async {
    await _openCreateLevel(tester, createLevel: (_, __) async {});

    await tester.tap(find.text('إنشاء المستوى'));
    await tester.pumpAndSettle();

    expect(find.text('أدخل رمز المستوى وعنوانه.'), findsOneWidget);
    expect(find.text('open-level'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('valid level details are submitted and return success',
      (tester) async {
    String? submittedId;
    String? submittedTitle;
    await _openCreateLevel(tester, createLevel: (id, title) async {
      submittedId = id;
      submittedTitle = title;
    });

    await tester.enterText(find.byType(TextField).at(0), 'level-01');
    await tester.enterText(find.byType(TextField).at(1), 'مقدمة البرمجة');
    await tester.tap(find.text('إنشاء المستوى'));
    await tester.pumpAndSettle();

    expect(submittedId, 'level-01');
    expect(submittedTitle, 'مقدمة البرمجة');
    expect(find.text('open-level'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creation failure remains visible and preserves entered values',
      (tester) async {
    await _openCreateLevel(tester, createLevel: (_, __) async {
      throw Exception('تعذر الحفظ مؤقتاً.');
    });

    await tester.enterText(find.byType(TextField).at(0), 'level-02');
    await tester.enterText(find.byType(TextField).at(1), 'مستوى تجريبي');
    await tester.tap(find.text('إنشاء المستوى'));
    await tester.pumpAndSettle();

    expect(find.text('تعذر الحفظ مؤقتاً.'), findsOneWidget);
    expect(find.text('open-level'), findsNothing);
    expect(find.byType(TextField).at(0), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late creation completion does not navigate after leaving the page',
      (tester) async {
    final completion = Completer<void>();
    await _openCreateLevel(tester, createLevel: (_, __) => completion.future);

    await tester.enterText(find.byType(TextField).at(0), 'level-late');
    await tester.enterText(find.byType(TextField).at(1), 'مستوى متأخر');
    await tester.tap(find.text('إنشاء المستوى'));
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    completion.complete();
    await tester.pumpAndSettle();

    expect(find.text('open-level'), findsOneWidget);
    expect(find.text('مستوى جديد — flutter'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
