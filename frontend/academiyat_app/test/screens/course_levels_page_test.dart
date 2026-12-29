import 'package:academiyat_app/screens/catalogue/course_levels_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('course levels render localized titles in curriculum order',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CourseLevelsPage(
        academyId: 'technology',
        courseId: 'flutter',
        courseTitle: 'Flutter',
        loadLevels: () async => [
          {
            'id': 'level-2',
            'order': 2,
            'title': {'ar': 'المستوى الثاني', 'en': 'Level two'},
          },
          {
            'id': 'level-1',
            'order': 1,
            'title': {'ar': 'أساسيات البرمجة', 'en': 'Programming basics'},
          },
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أساسيات البرمجة'), findsOneWidget);
    expect(find.text('المستوى الثاني'), findsOneWidget);
    expect(find.text('level-1'), findsOneWidget);
    expect(tester.getTopLeft(find.text('أساسيات البرمجة')).dy,
        lessThan(tester.getTopLeft(find.text('المستوى الثاني')).dy));
    expect(tester.takeException(), isNull);
  });


  testWidgets('course level titles follow the configured visible languages',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CourseLevelsPage(
        academyId: 'language',
        courseId: 'turkish',
        courseTitle: 'Türkçe Öğren',
        locales: const ['tr', 'en'],
        loadLevels: () async => [
          {
            'id': 'level-a1',
            'order': 1,
            'title': {
              'ar': 'المبتدئ',
              'tr': 'Başlangıç',
              'en': 'Beginner',
            },
          },
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Başlangıç'), findsOneWidget);
    expect(find.text('المبتدئ'), findsNothing);
    expect(find.text('Türkçe Öğren'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty curriculum explains that no levels are published',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CourseLevelsPage(
        academyId: 'technology',
        courseId: 'flutter',
        loadLevels: () async => [],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد مستويات منشورة لهذه الدورة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('course levels can recover after a temporary load failure',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CourseLevelsPage(
        academyId: 'technology',
        courseId: 'flutter',
        loadLevels: () async {
          attempts++;
          if (attempts == 1) {
            throw Exception('تعذر تحميل محتوى الدورة (HTTP 503).');
          }
          return [
            {'id': 'level-1', 'title': {'ar': 'المستوى المستعاد'}},
          ];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل محتوى الدورة (HTTP 503).'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('المستوى المستعاد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
