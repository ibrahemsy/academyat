import 'package:academiyat_app/screens/admin/creator_payout_requests_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('payout queue shows request details and valid next actions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorPayoutRequestsPage(loadRequests: ({required status}) async => [
        {
          'id': 'payout-01',
          'email': 'creator@example.com',
          'publicSlug': 'tech-creator',
          'amountMinor': 12500,
          'currencyCode': 'USD',
          'status': 'requested',
          'createdAt': '2026-12-14T10:00:00Z',
          'payoutProvider': 'bank_transfer',
          'destinationReference': 'ACCOUNT-REF',
        },
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('طلبات سحب أرباح المنشئين'), findsOneWidget);
    expect(find.textContaining('creator@example.com'), findsOneWidget);
    expect(find.textContaining('12500 USD'), findsOneWidget);
    expect(find.textContaining('tech-creator'), findsOneWidget);
    await tester.tap(find.textContaining('creator@example.com'));
    await tester.pumpAndSettle();
    expect(find.text('طريقة الاستلام'), findsOneWidget);
    expect(find.text('bank_transfer'), findsOneWidget);
    expect(find.text('مرجع الوجهة'), findsOneWidget);
    expect(find.text('ACCOUNT-REF', findRichText: true), findsOneWidget);
    expect(find.text('بدء المراجعة'), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout queue displays an empty filtered state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorPayoutRequestsPage(loadRequests: ({required status}) async => []),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد طلبات بهذه الحالة.'), findsOneWidget);
    expect(find.text('تصفية حسب الحالة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payout queue can retry after a temporary service failure',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CreatorPayoutRequestsPage(loadRequests: ({required status}) async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل طلبات السحب.');
        return [
          {
            'id': 'payout-02',
            'email': 'recovered@example.com',
            'publicSlug': 'recovered',
            'amountMinor': 7000,
            'currencyCode': 'EUR',
            'status': 'under_review',
            'createdAt': '2026-12-15T10:00:00Z',
          },
        ];
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل طلبات السحب.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.textContaining('recovered@example.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
