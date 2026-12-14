import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/catalogue/assessment_page.dart';

void main() {
  testWidgets('shows assessment content from an injected demo loader',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-demo',
        loadAssessment: () async => {
          'id': 'assessment-demo',
          'title': 'اختبار تجريبي',
          'questions': [
            {
              'id': 'q1',
              'prompt': 'ما ناتج 2 + 2؟',
              'type': 'single_choice',
              'choices': [
                {'id': 'a', 'label': '3'},
                {'id': 'b', 'label': '4'},
              ],
            },
          ],
        },
      ),
    ));

    await tester.pumpAndSettle();
    expect(find.text('اختبار تجريبي'), findsOneWidget);
    expect(find.text('ما ناتج 2 + 2؟'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('تسليم الإجابات'), findsOneWidget);
  });

  testWidgets('offers retry after assessment loading fails', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-demo',
        loadAssessment: () async {
          attempts++;
          if (attempts == 1) throw Exception('تعذر تحميل الاختبار');
          return {
            'id': 'assessment-demo',
            'title': 'اختبار بعد إعادة المحاولة',
            'questions': [
              {'id': 'q1', 'prompt': 'سؤال تجريبي', 'type': 'short_answer'},
            ],
          };
        },
      ),
    ));

    await tester.pumpAndSettle();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('اختبار بعد إعادة المحاولة'), findsOneWidget);
    expect(find.text('سؤال تجريبي'), findsOneWidget);
  });

  testWidgets('disables submission when the assessment has no questions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-demo',
        loadAssessment: () async => {
          'id': 'assessment-demo',
          'title': 'اختبار فارغ',
          'questions': <Object>[],
        },
      ),
    ));

    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'تسليم الإجابات'),
    );
    expect(button.onPressed, isNull);
  });
}
