import 'package:academiyat_app/screens/instructor/educator_credentials_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('authenticated user without educator profile can start profile onboarding', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: EducatorCredentialsPage(
        loadProfile: () async => null,
        loadCredentials: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إنشاء ملف المدرّس'), findsNWidgets(2));
    expect(find.text('الاسم المهني'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
