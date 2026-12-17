import 'package:academiyat_app/screens/auth/forgot_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('password recovery displays an email request form', (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordPage()));

    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
    expect(find.text('استعادة الوصول إلى حسابك'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('البريد الإلكتروني'), findsOneWidget);
    expect(find.text('إرسال رابط الاستعادة'), findsOneWidget);

    await tester.tap(find.text('إرسال رابط الاستعادة'));
    await tester.pump();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a reset link opens the new password form', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ForgotPasswordPage(initialToken: 'opaque-reset-token')),
    );

    expect(find.text('تعيين كلمة مرور جديدة'), findsOneWidget);
    expect(find.text('رمز الاستعادة'), findsOneWidget);
    expect(find.text('كلمة المرور الجديدة'), findsOneWidget);
    expect(find.text('تأكيد كلمة المرور الجديدة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back action returns to the previous route', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ForgotPasswordPage(),
                  ),
                ),
                child: const Text('open recovery'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open recovery'));
    await tester.pumpAndSettle();
    expect(find.text('استعادة الوصول إلى حسابك'), findsOneWidget);

    await tester.tap(find.text('العودة إلى تسجيل الدخول'));
    await tester.pumpAndSettle();
    expect(find.text('open recovery'), findsOneWidget);
    expect(find.text('استعادة الوصول إلى حسابك'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
