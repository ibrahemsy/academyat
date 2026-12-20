import 'package:academiyat_app/screens/creator/creator_finance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

ButtonStyleButton _payoutButton(WidgetTester tester) {
  final finder = find.ancestor(
    of: find.text('طلب سحب الأرباح'),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  return tester.widget<ButtonStyleButton>(finder.first);
}

void main() {
  testWidgets('creator finance screen renders balances commissions and payouts',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorFinancePage(loadFinance: () async => {
        'balances': [
          {
            'status': 'available',
            'currencyCode': 'USD',
            'entryCount': 3,
            'grossAmountMinor': 30000,
            'platformAmountMinor': 3000,
            'creatorAmountMinor': 27000,
          },
        ],
        'recentCommissions': [
          {
            'creatorAmountMinor': 9000,
            'grossAmountMinor': 10000,
            'platformAmountMinor': 1000,
            'currencyCode': 'USD',
            'status': 'available',
            'createdAt': '2026-12-15',
          },
        ],
        'payoutRequests': [
          {
            'amountMinor': 5000,
            'currencyCode': 'USD',
            'status': 'under_review',
            'payoutProvider': 'bank_transfer',
            'destinationReference': 'BANK-REF-01',
            'createdAt': '2026-12-14',
          },
        ],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('الأرباح والعمولات والتسويات'), findsOneWidget);
    expect(find.text('ملخص العمولات حسب العملة والحالة'), findsOneWidget);
    expect(find.text('متاح • USD'), findsOneWidget);
    expect(find.textContaining('27000 USD'), findsOneWidget);
    expect(find.text('آخر قيود العمولات'), findsOneWidget);
    expect(find.textContaining('9000 USD'), findsOneWidget);
    expect(find.text('طلبات السحب'), findsOneWidget);
    expect(find.textContaining('BANK-REF-01'), findsOneWidget);
    expect(find.text('طلب سحب الأرباح'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creator finance screen explains empty financial history',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorFinancePage(loadFinance: () async => {
        'balances': [],
        'recentCommissions': [],
        'payoutRequests': [],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('لا توجد قيود عمولات مسجلة حتى الآن.'), findsOneWidget);
    expect(find.text('لا توجد قيود عمولات.'), findsOneWidget);
    expect(find.text('لا توجد طلبات سحب مسجلة.'), findsOneWidget);
    expect(
      find.text('لا يوجد رصيد متاح للسحب حالياً. يظهر طلب السحب عند توفر رصيد متاح بعملة صالحة.'),
      findsOneWidget,
    );
    final payoutButton = _payoutButton(tester);
    expect(payoutButton.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creator finance snapshot can be retried after temporary failure',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CreatorFinancePage(loadFinance: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل السجل المالي.');
        return {
          'balances': [
            {
              'status': 'available',
              'currencyCode': 'EUR',
              'entryCount': 1,
              'grossAmountMinor': 12000,
              'platformAmountMinor': 1200,
              'creatorAmountMinor': 10800,
            },
          ],
          'recentCommissions': [],
          'payoutRequests': [],
        };
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل السجل المالي.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('متاح • EUR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout currency choices exclude invalid codes and normalize valid codes',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorFinancePage(loadFinance: () async => {
        'balances': [
          {'status': 'available', 'currencyCode': 'usd'},
          {'status': 'available', 'currencyCode': 'invalid-code'},
          {'status': 'available', 'currencyCode': 'EUR'},
        ],
        'recentCommissions': [],
        'payoutRequests': [],
      }),
    ));
    await tester.pumpAndSettle();

    final payoutButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'طلب سحب الأرباح'),
    );
    expect(payoutButton.onPressed, isNotNull);

    await tester.tap(find.text('طلب سحب الأرباح'));
    await tester.pumpAndSettle();

    final currencyDropdown = tester.widget<DropdownButton<String>>(
      find.byType(DropdownButton<String>).first,
    );
    expect(
      currencyDropdown.items!.map((item) => item.value).toList(),
      ['EUR', 'USD'],
    );
    expect(tester.takeException(), isNull);
  });

}
