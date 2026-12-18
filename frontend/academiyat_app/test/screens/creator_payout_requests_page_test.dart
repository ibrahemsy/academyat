import 'dart:async';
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

  testWidgets('late payout review completion is ignored after leaving the page',
      (tester) async {
    final completion = Completer<void>();
    var reviewCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CreatorPayoutRequestsPage(
                  loadRequests: ({required status}) async => [
                    {
                      'id': 'payout-late',
                      'email': 'late@example.com',
                      'amountMinor': 4500,
                      'currencyCode': 'USD',
                      'status': 'requested',
                      'createdAt': '2026-12-18T10:00:00Z',
                    },
                  ],
                  reviewAction: (_, __, ___) {
                    reviewCalls++;
                    return completion.future;
                  },
                ),
              ),
            ),
            child: const Text('open-payout-queue'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open-payout-queue'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('late@example.com'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بدء المراجعة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await tester.pump();
    expect(reviewCalls, 1);

    // The in-flight state disables the remaining review controls.
    final actionButtons = tester.widgetList<OutlinedButton>(find.byType(OutlinedButton));
    expect(actionButtons.every((button) => button.onPressed == null), isTrue);

    await tester.pageBack();
    await tester.pumpAndSettle();
    completion.complete();
    await tester.pumpAndSettle();

    expect(find.text('open-payout-queue'), findsOneWidget);
    expect(find.text('طلبات سحب أرباح المنشئين'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirming a paid payout requires and forwards provider reference',
      (tester) async {
    String? reviewedId;
    String? reviewedStatus;
    String? reviewedReference;
    await tester.pumpWidget(MaterialApp(
      home: CreatorPayoutRequestsPage(
        loadRequests: ({required status}) async => [
          {
            'id': 'payout-paid',
            'email': 'paid@example.com',
            'amountMinor': 9900,
            'currencyCode': 'GBP',
            'status': 'processing',
            'createdAt': '2026-12-18T10:00:00Z',
          },
        ],
        reviewAction: (id, status, reference) async {
          reviewedId = id;
          reviewedStatus = status;
          reviewedReference = reference;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('paid@example.com'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد الدفع'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(find.text('تحديث حالة طلب السحب'), findsOneWidget);
    expect(reviewedId, isNull);

    await tester.enterText(find.byType(TextField), 'BANK-TRANSFER-REF-42');
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    expect(reviewedId, 'payout-paid');
    expect(reviewedStatus, 'paid');
    expect(reviewedReference, 'BANK-TRANSFER-REF-42');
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
