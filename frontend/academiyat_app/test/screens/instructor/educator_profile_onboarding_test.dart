import 'package:academiyat_app/screens/instructor/educator_credentials_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('authenticated user without educator profile can start profile onboarding', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: EducatorCredentialsPage(
        loadProfile: () async => null,
        loadCredentials: () async => <Map<String, dynamic>>[],
        loadCategories: () async => [
          {'code': 'school_teacher', 'displayName': {'ar': 'مدرس مدرسي'}},
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(find.text('الاسم المهني'), findsOneWidget);
    expect(find.text('لغات التدريس'), findsOneWidget);
    expect(find.text('أنماط التدريس'), findsOneWidget);
    expect(find.text('مجالات الاختصاص'), findsOneWidget);
    expect(find.text('مدرس مدرسي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
