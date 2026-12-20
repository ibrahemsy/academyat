import 'package:academiyat_app/screens/student/orders_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _order = <String, dynamic>{
  'orderId': 'order-1',
  'academyId': 'academy-1',
  'courseId': 'course-1',
  'courseTitle': 'أساسيات البرمجة',
  'paymentMethod': 'sham_cash',
  'createdAt': '2026-12-14T10:00:00Z',
  'status': 'pending_manual_review',
};

void main() {
  Widget page({
    required Future<({List<Map<String, dynamic>> orders, bool hasMore})> Function({
      required int limit,
      required int offset,
    }) load,
    Future<Map<String, dynamic>> Function(String orderId)? loadOrder,
  }) => MaterialApp(
        home: StudentOrdersPage(loadOrdersPage: load, loadOrder: loadOrder),
      );

  testWidgets('empty order history has a dedicated empty state', (tester) async {
    await tester.pumpWidget(page(
      load: ({required int limit, required int offset}) async => (orders: <Map<String, dynamic>>[], hasMore: false),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد طلبات دفع مسجلة بعد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders order details and refreshes its verified status', (tester) async {
    var refreshes = 0;
    await tester.pumpWidget(page(
      load: ({required int limit, required int offset}) async => (
        orders: offset == 0 ? [_order] : <Map<String, dynamic>>[],
        hasMore: false,
      ),
      loadOrder: (id) async {
        refreshes++;
        expect(id, 'order-1');
        return {
          'orderId': 'order-1',
          'academyId': 'academy-1',
          'courseId': 'course-1',
          'status': 'paid',
        };
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text('طلب order-1'), findsOneWidget);
    expect(find.textContaining('أساسيات البرمجة'), findsOneWidget);
    expect(find.textContaining('شام كاش'), findsOneWidget);
    expect(find.textContaining('قيد مراجعة الأكاديمية'), findsOneWidget);

    await tester.tap(find.byTooltip('تحديث الحالة'));
    await tester.pumpAndSettle();

    expect(refreshes, 1);
    expect(find.textContaining('مدفوع / معتمد'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server errors offer retry without an unnecessary login action', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(
      load: ({required int limit, required int offset}) async {
        calls++;
        if (calls == 1) throw Exception('تعذر تحميل الطلبات (HTTP 503)');
        return (orders: <Map<String, dynamic>>[], hasMore: false);
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('لا توجد طلبات دفع مسجلة بعد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authentication errors offer retry and sign-in', (tester) async {
    await tester.pumpWidget(page(
      load: ({required int limit, required int offset}) async =>
          Future<({List<Map<String, dynamic>> orders, bool hasMore})>.error(
        Exception('انتهت الجلسة. سجّل الدخول مجدداً.'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
