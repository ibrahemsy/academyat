import 'package:academiyat_app/screens/auth/forgot_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/services/auth_service.dart';

class FakePasswordResetAuthService extends AuthService {
  String? requestedEmail;
  String? confirmedToken;
  String? confirmedPassword;
  Object? requestError;
  Object? confirmError;

  @override
  Future<void> requestPasswordReset({required String email}) async {
    requestedEmail = email;
    if (requestError != null) throw requestError!;
  }

  @override
  Future<void> confirmPasswordReset({
    required String token,
    required String newPassword,
  }) async {
    confirmedToken = token;
    confirmedPassword = newPassword;
    if (confirmError != null) throw confirmError!;
  }
}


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

  testWidgets('submits reset request through the auth service and shows generic confirmation',
      (tester) async {
    final auth = FakePasswordResetAuthService();
    await tester.pumpWidget(MaterialApp(home: ForgotPasswordPage(authService: auth)));

    await tester.enterText(find.byType(TextFormField), 'student@example.com');
    await tester.tap(find.text('إرسال رابط الاستعادة'));
    await tester.pumpAndSettle();

    expect(auth.requestedEmail, 'student@example.com');
    expect(find.textContaining('إذا كان البريد مرتبطاً بحساب نشط'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirms a reset token and displays completion state', (tester) async {
    final auth = FakePasswordResetAuthService();
    await tester.pumpWidget(MaterialApp(
      home: ForgotPasswordPage(
        initialToken: 'secure-reset-token',
        authService: auth,
      ),
    ));

    await tester.enterText(find.byType(TextFormField).last, 'NewStrongPassword123!');
    await tester.tap(find.text('تأكيد كلمة المرور الجديدة'));
    await tester.pumpAndSettle();

    expect(auth.confirmedToken, 'secure-reset-token');
    expect(auth.confirmedPassword, 'NewStrongPassword123!');
    expect(find.textContaining('تم تغيير كلمة المرور بنجاح'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows server rejection when reset token is invalid', (tester) async {
    final auth = FakePasswordResetAuthService()
      ..confirmError = Exception('رابط الاستعادة غير صالح أو انتهت صلاحيته.');
    await tester.pumpWidget(MaterialApp(
      home: ForgotPasswordPage(
        initialToken: 'invalid-reset-token',
        authService: auth,
      ),
    ));

    await tester.enterText(find.byType(TextFormField).last, 'NewStrongPassword123!');
    await tester.tap(find.text('تأكيد كلمة المرور الجديدة'));
    await tester.pumpAndSettle();

    expect(find.text('رابط الاستعادة غير صالح أو انتهت صلاحيته.'), findsOneWidget);
    expect(find.text('تعيين كلمة مرور جديدة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows delivery failure and allows a later retry', (tester) async {
    final auth = FakePasswordResetAuthService()
      ..requestError = Exception('خدمة البريد غير متاحة حالياً.');
    await tester.pumpWidget(MaterialApp(home: ForgotPasswordPage(authService: auth)));

    await tester.enterText(find.byType(TextFormField), 'student@example.com');
    await tester.tap(find.text('إرسال رابط الاستعادة'));
    await tester.pumpAndSettle();

    expect(find.text('خدمة البريد غير متاحة حالياً.'), findsOneWidget);
    expect(find.text('إذا كان البريد مرتبطاً بحساب نشط'), findsNothing);

    auth.requestError = null;
    await tester.tap(find.text('إرسال رابط الاستعادة'));
    await tester.pumpAndSettle();

    expect(auth.requestedEmail, 'student@example.com');
    expect(find.textContaining('إذا كان البريد مرتبطاً بحساب نشط'), findsOneWidget);
    expect(find.text('خدمة البريد غير متاحة حالياً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects a short replacement password before calling the server',
      (tester) async {
    final auth = FakePasswordResetAuthService();
    await tester.pumpWidget(MaterialApp(
      home: ForgotPasswordPage(
        initialToken: 'secure-reset-token',
        authService: auth,
      ),
    ));

    await tester.enterText(find.byType(TextFormField).last, 'short');
    await tester.tap(find.text('تأكيد كلمة المرور الجديدة'));
    await tester.pumpAndSettle();

    expect(find.text('كلمة المرور يجب أن تتكون من 12 محرفاً على الأقل'), findsOneWidget);
    expect(auth.confirmedToken, isNull);
    expect(auth.confirmedPassword, isNull);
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
