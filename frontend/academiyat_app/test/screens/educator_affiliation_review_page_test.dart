import 'package:academiyat_app/screens/admin/educator_affiliation_review_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows an empty state when no educator affiliations await review',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationReviewPage(
        loadQueue: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مراجعة طلبات انتساب المدرّسين'), findsOneWidget);
    expect(find.text('لا توجد طلبات انتساب معلّقة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders affiliation details and both review decisions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationReviewPage(
        loadQueue: () async => [
          {
            'id': 'affiliation-1',
            'academyId': 'academy-demo',
            'userId': 'educator-7',
            'role': 'teacher',
            'createdAt': '2026-12-15T08:30:00Z',
          },
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('الأكاديمية: academy-demo'), findsOneWidget);
    expect(find.text('معرّف المدرّس: educator-7'), findsOneWidget);
    expect(find.text('الدور المطلوب: مدرّس'), findsOneWidget);
    expect(find.text('اعتماد الانتساب'), findsOneWidget);
    expect(find.text('رفض الطلب'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recovers from queue loading failure using retry',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationReviewPage(
        loadQueue: () async {
          attempts++;
          if (attempts == 1) throw Exception('تعذر تحميل الطلبات مؤقتاً.');
          return <Map<String, dynamic>>[];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل الطلبات مؤقتاً.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('لا توجد طلبات انتساب معلّقة.'), findsOneWidget);
    expect(find.text('تعذر تحميل الطلبات مؤقتاً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
