import 'dart:async';
import 'package:academiyat_app/screens/admin/subscription_plans_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page({
    required Future<List<Map<String, dynamic>>> Function() load,
    Future<void> Function(String, Map<String, dynamic>)? submit,
    Future<String?> Function()? loadToken,
  }) => MaterialApp(
        home: SubscriptionPlansPage(
          loadPlans: load,
          submitAction: submit,
          loadAccessToken: loadToken,
        ),
      );

  testWidgets('renders plans and their country/provider prices', (tester) async {
    await tester.pumpWidget(page(load: () async => [
      {
        'plan': {
          'id': 'plan-1',
          'planKey': 'professional',
          'displayName': {'ar': 'الخطة الاحترافية', 'en': 'Professional'},
          'billingInterval': 'monthly',
        },
        'prices': [
          {
            'amountMinor': 1299,
            'currencyCode': 'USD',
            'provider': 'web',
            'countryCode': 'GB',
            'effectiveUntil': 'ساري',
          },
        ],
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('الخطة الاحترافية'), findsOneWidget);
    expect(find.text('professional • monthly'), findsOneWidget);
    await tester.tap(find.text('الخطة الاحترافية'));
    await tester.pumpAndSettle();
    expect(find.text('1299 USD'), findsOneWidget);
    expect(find.textContaining('web • GB'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an explicit empty state', (tester) async {
    await tester.pumpWidget(page(load: () async => []));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد خطط اشتراك بعد.'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server errors expose retry and recover', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(load: () async {
      calls++;
      if (calls == 1) throw Exception('تعذر تحميل خطط الاشتراك (HTTP 503).');
      return [];
    }));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('لا توجد خطط اشتراك بعد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initial load does not start after disposal while token retrieval is pending',
      (tester) async {
    final token = Completer<String?>();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => SubscriptionPlansPage(
                  loadAccessToken: () => token.future,
                ),
              ),
            ),
            child: const Text('open-token-pending-plans'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open-token-pending-plans'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    token.complete('late-access-token');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('open-token-pending-plans'), findsOneWidget);
    expect(find.text('خطط الاشتراك والأسعار'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new plan dialog validates and submits a complete draft', (tester) async {
    String? submittedPath;
    Map<String, dynamic>? submittedBody;
    await tester.pumpWidget(page(
      load: () async => [],
      submit: (path, body) async {
        submittedPath = path;
        submittedBody = body;
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إنشاء الخطة'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل معرّفاً صالحاً واسم الخطة باللغتين.'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'pro-monthly');
    await tester.enterText(fields.at(1), 'الخطة الاحترافية');
    await tester.enterText(fields.at(2), 'Professional');
    await tester.enterText(fields.at(4), 'USD');
    await tester.enterText(fields.at(5), '1299');
    await tester.tap(find.text('إنشاء الخطة'));
    await tester.pumpAndSettle();

    expect(submittedPath, '/api/v1/admin/subscription-plans');
    expect(submittedBody?['planKey'], 'pro-monthly');
    expect(submittedBody?['currencyCode'], 'USD');
    expect(submittedBody?['amountMinor'], 1299);
    expect(find.text('تم إنشاء خطة الاشتراك.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('late plan submission completion is ignored after leaving the page',
      (tester) async {
    final completion = Completer<void>();
    var submissions = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => SubscriptionPlansPage(
                  loadPlans: () async => [],
                  submitAction: (_, __) {
                    submissions++;
                    return completion.future;
                  },
                ),
              ),
            ),
            child: const Text('open-subscription-plans'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open-subscription-plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'pro-monthly');
    await tester.enterText(fields.at(1), 'الخطة الاحترافية');
    await tester.enterText(fields.at(2), 'Professional');
    await tester.enterText(fields.at(4), 'USD');
    await tester.enterText(fields.at(5), '1299');
    await tester.tap(find.text('إنشاء الخطة'));
    await tester.pump();
    expect(submissions, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();
    completion.complete();
    await tester.pumpAndSettle();

    expect(find.text('open-subscription-plans'), findsOneWidget);
    expect(find.text('خطط الاشتراك والأسعار'), findsNothing);
    expect(tester.takeException(), isNull);
  });



  testWidgets('new plan price accepts an optional country and sends the API contract',
      (tester) async {
    const planId = '4cbd36c8-6b3b-4e7e-8c9b-1a8f0d53c123';
    String? submittedPath;
    Map<String, dynamic>? submittedBody;
    await tester.pumpWidget(page(
      load: () async => [
        {
          'plan': {
            'id': planId,
            'planKey': 'professional',
            'displayName': {'ar': 'الخطة الاحترافية', 'en': 'Professional'},
            'billingInterval': 'monthly',
          },
          'prices': [],
        },
      ],
      submit: (path, body) async {
        submittedPath = path;
        submittedBody = body;
      },
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الخطة الاحترافية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة سعر / تحديث السعر'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('حفظ السعر'));
    await tester.pumpAndSettle();
    expect(
      find.text('أدخل رمز عملة صحيحاً ورمز دولة صحيحاً إن وجد وسعراً وسبب التغيير.'),
      findsOneWidget,
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'USD');
    await tester.enterText(fields.at(2), '250');
    await tester.enterText(fields.at(4), 'Regional price adjustment');
    await tester.tap(find.text('حفظ السعر'));
    await tester.pumpAndSettle();

    expect(
      submittedPath,
      '/api/v1/admin/subscription-plans/$planId/prices',
    );
    expect(submittedBody?['currencyCode'], 'USD');
    expect(submittedBody?['provider'], 'web');
    expect(submittedBody?['countryCode'], isNull);
    expect(submittedBody?['amountMinor'], 250);
    expect(submittedBody?['reason'], 'Regional price adjustment');
    expect(find.text('تم إضافة السعر الجديد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


}
