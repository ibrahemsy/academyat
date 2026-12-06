import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  final lessons = <Map<String, dynamic>>[
    {
      'id': 'lesson-1',
      'title': {'ar': 'مقدمة الدرس', 'en': 'Lesson introduction'},
      'description': {'ar': 'شرح تمهيدي', 'en': 'Introduction'},
      'content': {
        'blocks': [
          {
            'type': 'text',
            'text': {'ar': 'هذا نص الدرس الأول', 'en': 'First lesson text'},
          },
          {'type': 'code', 'code': 'print("hello");'},
        ],
      },
    },
    {
      'id': 'lesson-2',
      'title': {'ar': 'الدرس الثاني', 'en': 'Second lesson'},
      'content': {
        'blocks': [
          {
            'type': 'text',
            'text': {'ar': 'محتوى الدرس الثاني', 'en': 'Second lesson content'},
          },
        ],
      },
    },
  ];

  testWidgets('renders localized lesson text and selectable code', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorMarketplaceLessonPage(
        courseTitle: 'دورة تجريبية',
        levelTitle: 'المستوى الأول',
        unitTitle: 'الوحدة الأولى',
        lessons: lessons,
        initialIndex: 0,
      ),
    ));

    expect(find.text('مقدمة الدرس'), findsOneWidget);
    expect(find.text('هذا نص الدرس الأول'), findsOneWidget);
    expect(find.text('print("hello");'), findsOneWidget);
    expect(find.text('الدرس 1 من 2'), findsOneWidget);
  });

  testWidgets('moves to the next lesson and disables navigation at the end',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorMarketplaceLessonPage(
        courseTitle: 'دورة تجريبية',
        levelTitle: 'المستوى الأول',
        unitTitle: 'الوحدة الأولى',
        lessons: lessons,
        initialIndex: 0,
      ),
    ));

    await tester.tap(find.text('الدرس التالي'));
    await tester.pumpAndSettle();

    expect(find.text('الدرس الثاني'), findsOneWidget);
    expect(find.text('محتوى الدرس الثاني'), findsOneWidget);
    expect(find.text('الدرس 2 من 2'), findsOneWidget);
    expect(tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('الدرس التالي'),
        matching: find.byType(FilledButton),
      ).first,
    ).onPressed, isNull);
  });
}
