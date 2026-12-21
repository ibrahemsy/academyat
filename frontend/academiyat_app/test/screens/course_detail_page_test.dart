import 'package:academiyat_app/screens/catalogue/course_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {

  test('course language profile resolves the visible languages in order', () {
    expect(
      courseVisibleLocales({
        'learningProfile': {
          'instructionLocales': ['ar'],
          'targetLocales': ['tr'],
          'bridgeLocales': ['en'],
          'visibleLanguages': ['ar', 'tr', 'en'],
          'showBridgeLanguage': true,
        },
      }),
      ['ar', 'tr', 'en'],
    );
  });

  test('course language profile can hide bridge languages', () {
    expect(
      courseVisibleLocales({
        'learningProfile': {
          'instructionLocales': ['ar'],
          'targetLocales': ['tr'],
          'bridgeLocales': ['en'],
          'visibleLanguages': ['ar', 'tr', 'en'],
          'showBridgeLanguage': false,
        },
      }),
      ['ar', 'tr'],
    );
  });

  test('course without a language profile uses the standard language set', () {
    expect(courseVisibleLocales({'title': 'General course'}), ['ar', 'tr', 'en']);
  });


  testWidgets('course detail never displays a translation hidden by the course profile',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CourseDetailPage(
        academyId: 'academy-demo',
        courseId: 'course-hidden-locale',
        courseSummary: {
          'title': {'ar': 'عنوان مخفي', 'en': 'Hidden title'},
          'description': {'ar': 'وصف مخفي', 'en': 'Hidden description'},
          'learningProfile': {
            'visibleLanguages': ['tr'],
            'bridgeLocales': ['en'],
            'showBridgeLanguage': false,
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('course-hidden-locale'), findsWidgets);
    expect(find.text('عنوان مخفي'), findsNothing);
    expect(find.text('Hidden title'), findsNothing);
    expect(find.text('وصف مخفي'), findsNothing);
    expect(find.text('Hidden description'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('does not restore the defaults when every configured locale is hidden',
      () {
    expect(
      courseVisibleLocales({
        'learningProfile': {
          'visibleLanguages': ['en'],
          'bridgeLocales': ['en'],
          'showBridgeLanguage': false,
        },
      }),
      isEmpty,
    );
  });

  testWidgets('free course detail renders localized information and status',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CourseDetailPage(
        academyId: 'technology',
        courseId: 'flutter',
        courseSummary: {
          'title': {'ar': 'تعلم Flutter', 'en': 'Learn Flutter'},
          'description': {'ar': 'مسار عملي لبناء التطبيقات.', 'en': 'Build apps.'},
          'category': {'ar': 'البرمجة'},
          'language': {'ar': 'العربية'},
          'pricing': {'isFree': true, 'amountMinor': 0},
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعلم Flutter'), findsNWidgets(2));
    expect(find.text('مسار عملي لبناء التطبيقات.'), findsOneWidget);
    expect(find.text('التصنيف: البرمجة'), findsOneWidget);
    expect(find.text('لغة الدورة: العربية'), findsOneWidget);
    expect(find.text('دورة مجانية'), findsOneWidget);
    expect(find.text('التسجيل في الدورة'), findsOneWidget);
    expect(find.text('تُفتح المستويات بعد اعتماد التسجيل'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paid course detail displays the discounted payable amount',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CourseDetailPage(
        academyId: 'technology',
        courseId: 'flutter-pro',
        courseSummary: {
          'title': {'ar': 'Flutter المتقدم'},
          'pricing': {
            'isFree': false,
            'currencyCode': 'USD',
            'amountMinor': 12500,
            'discountMinor': 2500,
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Flutter المتقدم'), findsNWidgets(2));
    expect(find.text('السعر: 100.00 USD'), findsOneWidget);
    expect(find.text('طلب شراء / دفع'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid pricing is clearly marked and never shown as free',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CourseDetailPage(
        academyId: 'technology',
        courseId: 'unpriced',
        courseSummary: {
          'title': 'دورة قيد التسعير',
          'pricing': {'isFree': true, 'amountMinor': 2500},
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('التسعير غير مكتمل'), findsOneWidget);
    expect(find.text('دورة مجانية'), findsNothing);
    expect(find.text('طلب شراء / دفع'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
