import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/catalogue/assessment_page.dart';

void main() {

  testWidgets('assessment does not reveal content in hidden locales',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-hidden-locale',
        locales: const ['tr'],
        loadAssessment: () async => {
          'id': 'assessment-hidden-locale',
          'title': {
            'ar': 'عنوان باللغة المخفية',
            'en': 'Title in hidden language',
          },
          'questions': [
            {
              'id': 'question-1',
              'prompt': {
                'ar': 'نص السؤال باللغة المخفية',
                'en': 'Question in hidden language',
              },
              'type': 'single_choice',
              'choices': [
                {
                  'id': 'option-1',
                  'label': {
                    'ar': 'خيار مخفي',
                    'en': 'Hidden option',
                  },
                },
              ],
            },
          ],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('assessment-hidden-locale'), findsOneWidget);
    expect(find.text('عنوان باللغة المخفية'), findsNothing);
    expect(find.text('Title in hidden language'), findsNothing);
    expect(find.text('نص السؤال باللغة المخفية'), findsNothing);
    expect(find.text('Question in hidden language'), findsNothing);
    expect(find.text('خيار مخفي'), findsNothing);
    expect(find.text('Hidden option'), findsNothing);
    expect(find.text('لا تتوفر ترجمة ضمن اللغات المختارة.'), findsWidgets);
    expect(tester.takeException(), isNull);
  });


  testWidgets('uses the first visible course locale for the assessment title',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-localized-title',
        locales: const ['tr', 'en'],
        loadAssessment: () async => {
          'id': 'assessment-localized-title',
          'title': {
            'ar': 'اختبار متعدد اللغات',
            'tr': 'Çok dilli sınav',
            'en': 'Multilingual assessment',
          },
          'questions': <Object>[],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Çok dilli sınav'), findsOneWidget);
    expect(find.text('اختبار متعدد اللغات'), findsNothing);
    expect(tester.takeException(), isNull);
  });



  testWidgets('renders assessment prompts and choices in configured languages',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-localized',
        loadAssessment: () async => {
          'id': 'assessment-localized',
          'title': 'اختبار متعدد اللغات',
          'questions': [
            {
              'id': 'q1',
              'prompt': {
                'ar': 'ما معنى كلمة مرحباً؟',
                'tr': 'Merhaba ne anlama gelir?',
                'en': 'What does hello mean?',
              },
              'type': 'single_choice',
              'options': [
                {
                  'id': 'a',
                  'text': {
                    'ar': 'وداعاً',
                    'tr': 'Hoşça kal',
                    'en': 'Goodbye',
                  },
                },
                {
                  'id': 'b',
                  'text': {
                    'ar': 'أهلاً',
                    'tr': 'Selam',
                    'en': 'Welcome',
                  },
                },
              ],
            },
          ],
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ما معنى كلمة مرحباً؟'), findsOneWidget);
    expect(find.text('Merhaba ne anlama gelir?'), findsOneWidget);
    expect(find.text('What does hello mean?'), findsOneWidget);
    expect(find.text('وداعاً'), findsOneWidget);
    expect(find.text('Hoşça kal'), findsOneWidget);
    expect(find.text('Goodbye'), findsOneWidget);
    expect(find.text('أهلاً'), findsOneWidget);
    expect(find.text('Selam'), findsOneWidget);
    expect(find.text('Welcome'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });



  testWidgets('shows an Arabic message when the server rejects a required answer',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-required',
        enrollmentId: 'enrollment-demo',
        loadAssessment: () async => {
          'id': 'assessment-required',
          'title': 'اختبار إلزامي',
          'questions': [
            {
              'id': 'q1',
              'prompt': 'أجب عن السؤال',
              'type': 'short_answer',
            },
          ],
        },
        submitAssessment: (_) async {
          throw Exception('required_question_unanswered');
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'إجابة');
    await tester.tap(find.text('تسليم الإجابات'));
    await tester.pumpAndSettle();

    expect(
      find.text('أجب عن جميع الأسئلة الإلزامية قبل تسليم الاختبار.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });



  testWidgets('blocks submission until every required question is answered',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var submissions = 0;
    Map<String, List<String>>? submittedAnswers;
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-required',
        enrollmentId: 'enrollment-demo',
        loadAssessment: () async => {
          'id': 'assessment-required',
          'title': 'اختبار الأسئلة المطلوبة',
          'questions': [
            {'id': 'q1', 'prompt': 'السؤال الأول', 'type': 'short_answer'},
            {'id': 'q2', 'prompt': 'السؤال الاختياري', 'type': 'short_answer', 'required': false},
          ],
        },
        submitAssessment: (answers) async {
          submissions++;
          submittedAnswers = answers;
          return {'score': 1, 'maxScore': 1, 'passed': true};
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إلزامي'), findsOneWidget);
    expect(find.text('اختياري'), findsOneWidget);
    await tester.ensureVisible(find.text('تسليم الإجابات'));
    await tester.tap(find.text('تسليم الإجابات'));
    await tester.pumpAndSettle();

    expect(submissions, 0);
    expect(find.textContaining('الأسئلة المتبقية: 1'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField).first,
      'إجابة السؤال الأول',
    );
    await tester.ensureVisible(find.text('تسليم الإجابات'));
    await tester.tap(find.text('تسليم الإجابات'));
    await tester.pumpAndSettle();

    expect(submissions, 1);
    expect(submittedAnswers, {'q1': ['إجابة السؤال الأول']});
    expect(find.textContaining('تم التسليم'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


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
              'options': [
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
    expect(find.textContaining('ما ناتج 2 + 2؟'), findsOneWidget);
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
    expect(find.textContaining('سؤال تجريبي'), findsOneWidget);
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
    final button = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('assessment-submit-button')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('submits normalized answers and displays score with pass outcome',
      (tester) async {
    Map<String, List<String>>? submitted;
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-demo',
        enrollmentId: 'enrollment-demo',
        loadAssessment: () async => {
          'id': 'assessment-demo',
          'title': 'اختبار النتيجة',
          'questions': [
            {
              'id': 'q1',
              'prompt': 'اختر الإجابة الصحيحة',
              'type': 'single_choice',
              'options': [
                {'id': 'a', 'label': '3'},
                {'id': 'b', 'label': '4'},
              ],
            },
          ],
        },
        submitAssessment: (answers) async {
          submitted = answers;
          return {'score': 1, 'maxScore': 1, 'passed': true};
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('4'));
    await tester.tap(find.text('تسليم الإجابات'));
    await tester.pumpAndSettle();

    expect(submitted, {'q1': ['b']});
    expect(find.text('تم التسليم. النتيجة: 1 من 1. اجتزت الاختبار بنجاح.'),
        findsOneWidget);
    final button = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('assessment-submit-button')),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clearly reports an unsuccessful assessment result',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AssessmentPage(
        academyId: 'academy-demo',
        courseId: 'course-demo',
        assessmentId: 'assessment-demo',
        enrollmentId: 'enrollment-demo',
        loadAssessment: () async => {
          'id': 'assessment-demo',
          'title': 'اختبار لم يجتز',
          'questions': [
            {'id': 'q1', 'prompt': 'أجب', 'type': 'short_answer'},
          ],
        },
        submitAssessment: (_) async =>
            {'score': 0, 'maxScore': 1, 'passed': false},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'إجابة');
    await tester.tap(find.text('تسليم الإجابات'));
    await tester.pumpAndSettle();

    expect(find.text('تم التسليم. النتيجة: 0 من 1. لم تجتز الاختبار.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
