import 'package:academiyat_app/screens/auth/forgot_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('validates email and displays local recovery preview', (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordPage()));

    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل البريد الإلكتروني.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('forgot-password-email')),
      'not-an-email',
    );
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('forgot-password-email')),
      'learner@example.com',
    );
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('تم التحقق من صيغة البريد الإلكتروني'), findsOneWidget);
    expect(
      find.textContaining('لم يتم إرسال بريد أو طلب رمز تحقق'),
      findsOneWidget,
    );
  });
}
