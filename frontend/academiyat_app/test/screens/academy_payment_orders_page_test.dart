import 'package:academiyat_app/screens/admin/payment_orders_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const sampleOrder = <String, dynamic>{
  'orderId': '123e4567-e89b-42d3-a456-426614174000',
  'learnerEmail': 'student@example.com',
  'courseId': 'python-basics',
  'status': 'pending_manual_review',
  'paymentMethod': 'sham_cash',
  'currencyCode': 'SYP',
  'totalMinor': 125000,
  'subtotalMinor': 150000,
  'discountMinor': 25000,
  'items': [
    {'courseId': 'python-basics', 'courseTitle': 'أساسيات بايثون'},
  ],
  'createdAt': '2026-12-15T09:30:00Z',
  'evidenceReference': 'SHAM-REF-2026',
};

void main() {
  Widget page(PaymentOrdersLoader loader) => MaterialApp(
        home: AcademyPaymentOrdersPage(academyId: 'academy-1', loadOrders: loader),
      );

  testWidgets('renders validated manual payment orders', (tester) async {
    await tester.pumpWidget(page(({required offset}) async => [sampleOrder]));
    await tester.pumpAndSettle();

    expect(find.text('طلبات الدفع — academy-1'), findsOneWidget);
    expect(find.textContaining('student@example.com'), findsOneWidget);
    expect(find.textContaining('أساسيات بايثون'), findsOneWidget);
    expect(find.textContaining('شام كاش'), findsOneWidget);
    expect(find.textContaining('SHAM-REF-2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an empty page when there are no pending payment orders', (tester) async {
    await tester.pumpWidget(page(({required offset}) async => []));
    await tester.pumpAndSettle();

    expect(find.text('طلبات الدفع — academy-1'), findsOneWidget);
    expect(find.text('من 0'), findsOneWidget);
    expect(find.text('السابق'), findsOneWidget);
    expect(find.text('التالي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retries loading after a temporary payment-orders failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(({required offset}) async {
      calls++;
      if (calls == 1) throw Exception('تعذر الاتصال بالخدمة.');
      return [sampleOrder];
    }));
    await tester.pumpAndSettle();

    expect(find.text('تعذر الاتصال بالخدمة.'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.textContaining('student@example.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
