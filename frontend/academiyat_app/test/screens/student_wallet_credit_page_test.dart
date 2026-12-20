import 'dart:convert';

import 'package:academiyat_app/screens/admin/student_wallet_credit_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'admin wallet credit preserves idempotency key after ambiguous response',
    (tester) async {
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var attempt = 0;
      final idempotencyKeys = <String>[];
      final requestBodies = <Map<String, dynamic>>[];
      final pendingStorage = <String, String>{};
      Future<String?> readStoredValue(String key) async => pendingStorage[key];
      Future<void> writeStoredValue(String key, String value) async {
        pendingStorage[key] = value;
      }
      Future<void> deleteStoredValue(String key) async {
        pendingStorage.remove(key);
      }

      final client = MockClient((request) async {
        attempt++;
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/api/v1/admin/users/123e4567-e89b-42d3-a456-426614174000/wallet/credits',
        );
        expect(request.headers['Authorization'], 'Bearer test-token');
        idempotencyKeys.add(
          jsonDecode(request.body)['idempotencyKey'] as String,
        );
        requestBodies.add(
          jsonDecode(request.body) as Map<String, dynamic>,
        );
        if (attempt == 1) {
          return http.Response(
            jsonEncode({'message': 'temporary network failure'}),
            502,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({
            'transactionId': '223e4567-e89b-42d3-a456-426614174000',
            'balanceMinor': 15000,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      Future<void> pumpCreditPage() async {
        await tester.pumpWidget(
          MaterialApp(
            home: StudentWalletCreditPage(
              httpClient: client,
              loadAccessToken: () async => 'test-token',
              readStoredValue: readStoredValue,
              writeStoredValue: writeStoredValue,
              deleteStoredValue: deleteStoredValue,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpCreditPage();

      Future<void> enterField(String label, String value) async {
        final field = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }

      await enterField(
        'معرّف حساب الطالب (UUID)',
        '123e4567-e89b-42d3-a456-426614174000',
      );
      await enterField('رمز العملة (ISO 4217)', 'USD');
      await enterField('المبلغ بأصغر وحدة نقدية', '15000');
      await enterField('سبب إضافة الرصيد', 'تسديد رسوم نقدية معتمدة');
      await enterField('مرجع إيصال أو عملية التحصيل (اختياري)', 'RCPT-2026-001');

      final submit = find.text('اعتماد إضافة الرصيد');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(find.textContaining('تعذر إضافة الرصيد'), findsOneWidget);
      expect(idempotencyKeys, hasLength(1));
      expect(pendingStorage, hasLength(1));

      // Simulate closing the screen/app and opening a fresh screen instance.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpCreditPage();
      await enterField(
        'معرّف حساب الطالب (UUID)',
        '123e4567-e89b-42d3-a456-426614174000',
      );
      await enterField('رمز العملة (ISO 4217)', 'USD');
      await enterField('المبلغ بأصغر وحدة نقدية', '15000');
      await enterField('سبب إضافة الرصيد', 'تسديد رسوم نقدية معتمدة');
      await enterField('مرجع إيصال أو عملية التحصيل (اختياري)', 'RCPT-2026-001');

      final retrySubmit = find.text('اعتماد إضافة الرصيد');
      await tester.ensureVisible(retrySubmit);
      await tester.tap(retrySubmit);
      await tester.pumpAndSettle();

      expect(idempotencyKeys, hasLength(2));
      expect(idempotencyKeys[1], idempotencyKeys.first);
      expect(requestBodies[1], requestBodies.first);
      expect(find.textContaining('تم تسجيل إضافة الرصيد'), findsOneWidget);
      expect(pendingStorage, isEmpty);
      expect(tester.takeException(), isNull);
      client.close();
    },
  );

  testWidgets('wallet credit validates student UUID and positive amount',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = MockClient((_) async {
      fail('Invalid form must not call the API.');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: StudentWalletCreditPage(
          httpClient: client,
          loadAccessToken: () async => 'test-token',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final submit = find.text('اعتماد إضافة الرصيد');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('أدخل UUID صحيحاً لحساب الطالب.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });
}
