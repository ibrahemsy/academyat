import 'package:academiyat_app/screens/institution/institution_finance_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> sampleLedger({int page = 1}) => {
  'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
  'page': page,
  'pageSize': 25,
  'totalEntries': 2,
  'currencyBalances': [
    {'currencyCode': 'USD', 'balanceMinor': 12500},
    {'currencyCode': 'GBP', 'balanceMinor': 9000},
  ],
  'entries': [
    {
      'id': 'entry-1',
      'entryType': 'course_revenue',
      'direction': 'credit',
      'currencyCode': 'USD',
      'amountMinor': 15000,
      'description': 'Settled course order',
      'academyId': 'academy-north',
      'sourceOrderId': 'order-1',
      'externalReference': null,
    },
    {
      'id': 'entry-2',
      'entryType': 'expense',
      'direction': 'debit',
      'currencyCode': 'USD',
      'amountMinor': 2500,
      'description': 'Institution operating expense',
      'academyId': null,
      'sourceOrderId': null,
      'externalReference': 'invoice-1',
    },
  ],
};

void main() {
  testWidgets('academic manager is denied access and finance data is not loaded', (tester) async {
    var loads = 0;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_academic_manager',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async {
          loads++;
          return sampleLedger();
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا تملك صلاحية الوصول إلى مالية المؤسسة.'), findsOneWidget);
    expect(loads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance role sees currency-separated balances and ledger entries', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_finance',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async => sampleLedger(page: page),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('السجل المالي للمؤسسة'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
    expect(find.text('GBP'), findsOneWidget);
    expect(find.text('12500 USD'), findsOneWidget);
    expect(find.text('9000 GBP'), findsOneWidget);
    expect(find.text('Settled course order'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Institution operating expense'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Institution operating expense'), findsOneWidget);
    expect(find.textContaining('لا يتم جمع عملات مختلفة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('owner can post an expense with a stable idempotency key', (tester) async {
    Map<String, dynamic>? posted;
    var loads = 0;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_owner',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async {
          loads++;
          return sampleLedger(page: page);
        },
        createEntry: (request) async { posted = request; },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إضافة مصروف أو تسوية'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.enterText(fields.at(0), '500');
    await tester.enterText(fields.at(1), 'USD');
    await tester.enterText(fields.at(2), 'Internet service expense');
    await tester.enterText(fields.at(3), 'invoice-500');
    await tester.tap(find.text('حفظ القيد'));
    await tester.pumpAndSettle();

    expect(posted, isNotNull);
    expect(posted!['entryType'], 'expense');
    expect(posted!['direction'], 'debit');
    expect(posted!['currencyCode'], 'USD');
    expect(posted!['amountMinor'], 500);
    expect(posted!['idempotencyKey'], startsWith('institution-entry-'));
    expect(loads, greaterThanOrEqualTo(2));
    expect(find.text('تم تسجيل القيد المالي.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance officer can record a completed external refund', (tester) async {
    String? orderId;
    Map<String, dynamic>? refund;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_finance',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async => sampleLedger(page: page),
        recordRefund: (id, request) async {
          orderId = id;
          refund = request;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تسجيل استرداد منفذ'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(5));
    await tester.enterText(fields.at(0), 'b6d56f60-9e28-4f2d-bc62-83f15c4c9f81');
    await tester.enterText(fields.at(1), '2500');
    await tester.enterText(fields.at(2), 'USD');
    await tester.enterText(fields.at(3), 'Refund for cancelled course');
    await tester.enterText(fields.at(4), 'processor-refund-123');
    await tester.tap(find.text('تسجيل الاسترداد'));
    await tester.pumpAndSettle();

    expect(orderId, 'b6d56f60-9e28-4f2d-bc62-83f15c4c9f81');
    expect(refund!['amountMinor'], 2500);
    expect(refund!['currencyCode'], 'USD');
    expect(refund!['externalReference'], 'processor-refund-123');
    expect(refund!['idempotencyKey'], startsWith('institution-refund-'));
    expect(find.text('تم تسجيل الاسترداد وتحديث حالة الطلب.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('currency filter reloads entries without merging currency balances', (tester) async {
    String? selectedCurrency;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_admin',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async {
          selectedCurrency = currencyCode;
          return sampleLedger(page: page);
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GBP').last);
    await tester.pumpAndSettle();

    expect(selectedCurrency, 'GBP');
    expect(find.text('12500 USD'), findsOneWidget);
    expect(find.text('9000 GBP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finance officer reverses a manual entry without mutating the source', (tester) async {
    String? reversedEntryId;
    Map<String, dynamic>? reversal;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_finance',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async =>
            sampleLedger(page: page),
        reverseEntry: (entryId, request) async {
          reversedEntryId = entryId;
          reversal = request;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byTooltip('عكس القيد'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byTooltip('عكس القيد'), findsOneWidget);
    await tester.tap(find.byTooltip('عكس القيد'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.at(0), 'Reverse duplicate expense posting');
    await tester.enterText(fields.at(1), 'correction-ref-01');
    await tester.tap(find.text('تأكيد العكس'));
    await tester.pumpAndSettle();

    expect(reversedEntryId, 'entry-2');
    expect(reversal!['description'], 'Reverse duplicate expense posting');
    expect(reversal!['externalReference'], 'correction-ref-01');
    expect(reversal!['idempotencyKey'], startsWith('institution-reversal-'));
    expect(find.text('تم إنشاء القيد العكسي مع الحفاظ على السجل الأصلي.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authorized finance role can export the filtered statement', (tester) async {
    var exports = 0;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionFinancePage(
        institutionId: 'institution-1',
        institutionName: 'مؤسسة الشمال',
        role: 'institution_admin',
        loadLedger: ({required page, currencyCode, fromUtc, toUtc}) async =>
            sampleLedger(page: page),
        exportStatement: () async { exports++; },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تصدير CSV'));
    await tester.pumpAndSettle();

    expect(exports, 1);
    expect(tester.takeException(), isNull);
  });

}
