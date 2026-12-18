import 'dart:async';
import 'package:academiyat_app/screens/admin/creator_review_queue_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('creator review queue displays account details and decisions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorReviewQueuePage(loadQueue: () async => [
        {
          'id': 'creator-01',
          'publicSlug': 'tech-educator',
          'email': 'educator@example.com',
          'userId': 'user-01',
          'status': 'pending_review',
          'createdAt': '2026-12-14',
          'creatorTypes': 'programming, technology',
        },
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مراجعة منشئي المحتوى'), findsOneWidget);
    expect(find.text('طلبات بانتظار المراجعة: 1'), findsOneWidget);
    expect(find.text('tech-educator'), findsOneWidget);
    expect(find.text('البريد الإلكتروني: educator@example.com'), findsOneWidget);
    expect(find.text('معرّف الحساب: user-01'), findsOneWidget);
    expect(find.text('الحالة: pending_review'), findsOneWidget);
    expect(find.text('اعتماد'), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creator review queue shows an empty state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorReviewQueuePage(loadQueue: () async => []),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد طلبات منشئين بانتظار المراجعة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('creator review queue retries after a temporary failure',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CreatorReviewQueuePage(loadQueue: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل طلبات المنشئين.');
        return [
          {
            'id': 'creator-02',
            'publicSlug': 'recovered-creator',
            'email': 'new@example.com',
            'userId': 'user-02',
            'status': 'pending_review',
            'createdAt': '2026-12-15',
          },
        ];
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل طلبات المنشئين.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('recovered-creator'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late creator review completion is ignored after leaving the page',
      (tester) async {
    final completion = Completer<void>();
    var reviewCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => CreatorReviewQueuePage(
                  loadQueue: () async => [
                    {
                      'id': 'creator-late',
                      'publicSlug': 'late-creator',
                      'status': 'pending_review',
                      'createdAt': '2026-12-16',
                    },
                  ],
                  reviewAction: (_, __, ___) {
                    reviewCalls++;
                    return completion.future;
                  },
                ),
              ),
            ),
            child: const Text('open-review-queue'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open-review-queue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('اعتماد').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('اعتماد').last);
    await tester.pump();
    expect(reviewCalls, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();
    completion.complete();
    await tester.pumpAndSettle();

    expect(find.text('open-review-queue'), findsOneWidget);
    expect(find.text('مراجعة منشئي المحتوى'), findsNothing);
    expect(tester.takeException(), isNull);
  });

}
