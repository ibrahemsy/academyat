import 'package:academiyat_app/screens/catalogue/level_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('level displays localized units, lessons and assessments',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LevelDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        levelId: 'level-01',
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
