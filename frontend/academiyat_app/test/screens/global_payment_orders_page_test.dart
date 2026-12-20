import 'package:academiyat_app/models/academy.dart';
import 'package:academiyat_app/models/catalogue.dart';
import 'package:academiyat_app/screens/admin/global_payment_orders_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const academy = Academy(
    id: 'academy-demo',
    title: {'ar': 'أكاديمية الاختبار', 'en': 'Test Academy'},
    stage: 'professional',
  );

  testWidgets('lists academies for global payment review', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: GlobalPaymentOrdersPage(
        loadCatalogue: () async => const Catalogue(
          academies: [academy],
          courses: [],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مركز طلبات الدفع'), findsOneWidget);
    expect(find.text('أكاديمية الاختبار'), findsOneWidget);
    expect(find.text('academy-demo'), findsOneWidget);
    expect(find.text('الأكاديميات المتاحة: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a retry action when the academy catalogue fails', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: GlobalPaymentOrdersPage(
        loadCatalogue: () async {
          calls++;
          if (calls == 1) throw Exception('catalogue unavailable');
          return const Catalogue(academies: [academy], courses: []);
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل قائمة الأكاديميات.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('أكاديمية الاختبار'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
