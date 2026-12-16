import 'package:academiyat_app/screens/creator/earnings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('legacy earnings route delegates to the current finance screen', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorEarningsPage(loadFinance: () async => {
        'balances': [],
        'recentCommissions': [],
        'payoutRequests': [],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ملخص العمولات حسب العملة والحالة'), findsOneWidget);
    expect(find.text('طلب سحب الأرباح'), findsOneWidget);
    expect(find.text('لا توجد طلبات سحب مسجلة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('earnings screen displays commissions and payout requests',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorEarningsPage(loadEarnings: () async => {
        'commissions': [
          {'creatorAmountMinor': 12500, 'currencyCode': 'USD', 'status': 'available'},
        ],
        'payouts': [
          {'amountMinor': 5000, 'currencyCode': 'USD', 'status': 'under_review'},
        ],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('الأرباح والتسويات'), findsOneWidget);
    expect(find.text('العمولات'), findsOneWidget);
    expect(find.text('12500 USD'), findsOneWidget);
    expect(find.text('طلبات السحب'), findsOneWidget);
    expect(find.text('5000 USD'), findsOneWidget);
    expect(find.text('الحالة: available'), findsOneWidget);
    expect(find.text('الحالة: under_review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty earnings state explains that no records exist',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorEarningsPage(loadEarnings: () async => {
        'commissions': [],
        'payouts': [],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد قيود عمولة.'), findsOneWidget);
    expect(find.text('لا توجد طلبات سحب.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('temporary earnings failure can be retried',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CreatorEarningsPage(loadEarnings: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل الأرباح مؤقتاً.');
        return {
          'commissions': [
            {'creatorAmountMinor': 7200, 'currencyCode': 'EUR', 'status': 'available'},
          ],
          'payouts': [],
        };
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل الأرباح مؤقتاً.'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('7200 EUR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
