import 'package:academiyat_app/screens/admin/subscription_plans_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page({
    required Future<List<Map<String, dynamic>>> Function() load,
    Future<void> Function(String, Map<String, dynamic>)? submit,
  }) => MaterialApp(
        home: SubscriptionPlansPage(loadPlans: load, submitAction: submit),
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

    await tester.enterText(find.widgetWithText(TextField, 'معرّف الخطة (plan key)'), 'pro-monthly');
    await tester.enterText(find.widgetWithText(TextField, 'اسم الخطة بالعربية'), 'الخطة الاحترافية');
    await tester.enterText(find.widgetWithText(TextField, 'اسم الخطة بالإنجليزية'), 'Professional');
    await tester.enterText(find.widgetWithText(TextField, 'رمز العملة (3 أحرف)'), 'USD');
    await tester.enterText(find.widgetWithText(TextField, 'السعر بأصغر وحدة نقدية'), '1299');
    await tester.tap(find.text('إنشاء الخطة'));
    await tester.pumpAndSettle();

    expect(submittedPath, '/api/v1/admin/subscription-plans');
    expect(submittedBody?['planKey'], 'pro-monthly');
    expect(submittedBody?['currencyCode'], 'USD');
    expect(submittedBody?['amountMinor'], 1299);
    expect(find.text('تم إنشاء خطة الاشتراك.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
