import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/main.dart';

void main() {
  final assessment = <String, dynamic>{
    'id': 'assessment_1',
    'title': {'ar': 'اختبار تجريبي', 'en': 'Sample quiz'},
    'passThresholdPercent': 60,
    'questions': [
      {
        'id': 'question_01',
        'type': 'single_choice',
        'prompt': {'ar': 'ما الإجابة الصحيحة؟', 'en': 'Which answer is correct?'},
        'options': [
          {'id': 'option_01', 'text': {'ar': 'الخيار الأول', 'en': 'Option one'}},
          {'id': 'option_02', 'text': {'ar': 'الخيار الثاني', 'en': 'Option two'}},
        ],
      },
      {
        'id': 'question_02',
        'type': 'short_answer',
        'prompt': {'ar': 'اكتب إجابة قصيرة', 'en': 'Write a short answer'},
      },
    ],
  };

  testWidgets('shows published quiz questions but prevents preview submission',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreatorMarketplaceAssessmentCard(
          assessment: assessment,
          courseId: 'course-1',
          publicSlug: 'teacher',
          enrollmentId: null,
        ),
      ),
    ));

    expect(find.text('اختبار تجريبي'), findsOneWidget);
    expect(find.text('ما الإجابة الصحيحة؟'), findsOneWidget);
    expect(find.text('الخيار الأول'), findsOneWidget);
    expect(find.text('الخيار الثاني'), findsOneWidget);
    expect(find.text('يتاح تقديم الاختبار وحفظ نتيجته بعد التسجيل في الدورة.'),
        findsOneWidget);
    expect(find.text('إرسال الإجابات وتصحيح الاختبار'), findsNothing);
  });

  testWidgets('allows a learner preview to select a choice and enter text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CreatorMarketplaceAssessmentCard(
          assessment: assessment,
          courseId: 'course-1',
          publicSlug: 'teacher',
          enrollmentId: null,
        ),
      ),
    ));

    await tester.tap(find.text('الخيار الثاني'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'إجابة تجريبية');

    expect(find.text('إجابة تجريبية'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(
      find.ancestor(
        of: find.text('الخيار الثاني'),
        matching: find.byType(ChoiceChip),
      ).first,
    ).selected, isTrue);
  });
}
