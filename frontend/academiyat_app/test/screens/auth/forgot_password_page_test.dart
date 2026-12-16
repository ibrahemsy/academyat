import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/auth/forgot_password_page.dart';

void main() {
  testWidgets('password recovery does not simulate an unavailable reset flow',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: const ForgotPasswordPage(),
      ),
    );

    expect(find.text('استعادة كلمة المرور غير متاحة حالياً'), findsOneWidget);
    expect(find.textContaining('لن نطلب منك رمزاً غير صالح'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('العودة إلى تسجيل الدخول'), findsOneWidget);
  });
}
