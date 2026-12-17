import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/auth/forgot_password_page.dart';

void main() {
  testWidgets('password reset token opens the secure new-password form',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ForgotPasswordPage(initialToken: 'test-reset-token'),
      ),
    );

    expect(find.text('تعيين كلمة مرور جديدة'), findsOneWidget);
    expect(find.text('رمز الاستعادة'), findsOneWidget);
    expect(find.text('كلمة المرور الجديدة'), findsOneWidget);
    expect(find.text('تأكيد كلمة المرور الجديدة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
