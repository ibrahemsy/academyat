import 'package:academiyat_app/screens/instructor/educator_credentials_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page({
    required Future<Map<String, dynamic>?> Function() profile,
    Future<List<Map<String, dynamic>>> Function()? credentials,
  }) => MaterialApp(
        home: EducatorCredentialsPage(
          loadProfile: profile,
          loadCredentials: credentials ?? () async => [],
        ),
      );

  testWidgets('loads educator profile and credential records on entry', (tester) async {
    await tester.pumpWidget(page(
      profile: () async => {
        'displayName': 'مدرس تجريبي',
        'biography': 'خبرة في البرمجة',
      },
      credentials: () async => [
        {
          'id': 'credential-1',
          'title': 'بكالوريوس هندسة',
          'issuingOrganization': 'جامعة دمشق',
          'verificationStatus': 'pending_review',
        },
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('إضافة اعتماد مهني'), findsOneWidget);
    expect(find.text('اعتماداتي المسجلة'), findsOneWidget);
    expect(find.text('بكالوريوس هندسة'), findsOneWidget);
    expect(find.textContaining('قيد المراجعة'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing educator profile displays the creation form', (tester) async {
    await tester.pumpWidget(page(profile: () async => null));
    await tester.pumpAndSettle();

    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(find.text('الاسم المهني'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile server failure offers retry instead of a false create form', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(page(profile: () async {
      attempts++;
      if (attempts == 1) throw Exception('تعذر التحقق من ملف المدرّس (HTTP 503).');
      return null;
    }));
    await tester.pumpAndSettle();

    expect(find.text('تعذر التحقق من ملف المدرّس (HTTP 503).'), findsOneWidget);
    expect(find.text('إعادة التحقق'), findsOneWidget);
    expect(find.text('إنشاء ملف المدرّس'), findsNothing);

    await tester.tap(find.text('إعادة التحقق'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('credential-list errors keep profile available and allow refresh', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(page(
      profile: () async => {'displayName': 'مدرس تجريبي'},
      credentials: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل الاعتمادات (HTTP 503).');
        return [];
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text('إضافة اعتماد مهني'), findsOneWidget);
    expect(find.text('تعذر تحميل الاعتمادات (HTTP 503).'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث القائمة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('لا توجد اعتمادات مسجلة حتى الآن.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
