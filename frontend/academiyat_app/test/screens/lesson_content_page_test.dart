import 'package:academiyat_app/screens/catalogue/lesson_content_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders a structured science experiment for learners',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-experiment',
          'title': {'ar': 'تجربة التبخر'},
          'content': {
            'blocks': [
              {
                'id': 'experiment-one',
                'type': 'experiment',
                'title': {
                  'ar': 'تجربة التبخر',
                  'en': 'Evaporation experiment',
                },
                'subject': 'physics',
                'objective': {'ar': 'ملاحظة تحول الماء إلى بخار'},
                'materials': [
                  {'id': 'glass', 'name': {'ar': 'كأس زجاجي'}},
                  {'id': 'water', 'name': {'ar': 'ماء'}},
                ],
                'steps': [
                  {
                    'id': 'step-1',
                    'instruction': {'ar': 'ضع الماء في الكأس'},
                  },
                  {
                    'id': 'step-2',
                    'instruction': {'ar': 'راقب التبخر'},
                  },
                ],
                'safetyNotes': {'ar': 'ابتعد عن مصدر الحرارة'},
                'expectedResult': {'ar': 'يتحول جزء من الماء إلى بخار'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تجربة التبخر'), findsWidgets);
    expect(find.text('الفيزياء'), findsOneWidget);
    expect(find.text('هدف التجربة'), findsOneWidget);
    expect(find.text('ملاحظة تحول الماء إلى بخار'), findsOneWidget);
    expect(find.text('المواد والأدوات'), findsOneWidget);
    expect(find.text('كأس زجاجي'), findsOneWidget);
    expect(find.text('خطوات التنفيذ'), findsOneWidget);
    expect(find.text('ضع الماء في الكأس'), findsOneWidget);
    expect(find.text('النتيجة المتوقعة'), findsOneWidget);
    expect(find.text('يتحول جزء من الماء إلى بخار'), findsOneWidget);
    expect(find.text('السلامة'), findsOneWidget);
    expect(find.text('ابتعد عن مصدر الحرارة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
