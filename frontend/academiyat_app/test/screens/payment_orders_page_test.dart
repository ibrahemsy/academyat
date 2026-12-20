import 'package:academiyat_app/screens/admin/payment_orders_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const orderId = '123e4567-e89b-42d3-a456-426614174000';
  Map<String, dynamic> order() => {
    'orderId': orderId,
    'learnerEmail': 'student@example.test',
    'courseId': 'python',
    'status': 'pending_manual_review',
    'paymentMethod': 'sham_cash',
    'currencyCode': 'USD',
    'totalMinor': 2500,
    'subtotalMinor': 3000,
    'discountMinor': 500,
    'items': [{'courseId': 'python', 'courseTitle': 'أساسيات بايثون'}],
    'createdAt': '2026-12-14T10:30:00Z',
    'evidenceReference': 'SHAM-TRANSFER-123',
  };

  Widget page(Future<List<Map<String, dynamic>>> Function({required int offset}) load) =>
      MaterialApp(home: AcademyPaymentOrdersPage(academyId: 'academy-demo', loadOrders: load));

  testWidgets('renders payment order details and evidence for academy review', (tester) async {
    await tester.pumpWidget(page(({required offset}) async => [order()]));
    await tester.pumpAndSettle();
    expect(find.textContaining('student@example.test'), findsOneWidget);
    expect(find.textContaining('أساسيات بايثون'), findsOneWidget);
    expect(find.textContaining('شام كاش'), findsOneWidget);
    expect(find.textContaining('SHAM-TRANSFER-123'), findsOneWidget);
    expect(find.byTooltip('اعتماد'), findsOneWidget);
    expect(find.byTooltip('رفض'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an empty review queue and disables pagination', (tester) async {
    await tester.pumpWidget(page(({required offset}) async => []));
    await tester.pumpAndSettle();
    expect(find.text('من 0'), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'التالي')).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offers retry after a temporary payment queue failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(({required offset}) async {
      calls++;
      if (calls == 1) throw Exception('تعذر الاتصال (HTTP 503).');
      return [order()];
    }));
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.textContaining('student@example.test'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
