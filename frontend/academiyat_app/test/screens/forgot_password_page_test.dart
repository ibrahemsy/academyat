import 'package:academiyat_app/screens/auth/forgot_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('password recovery clearly reports that the server flow is unavailable',
      (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: ForgotPasswordPage()),
    );

    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور غير متاحة حالياً'), findsOneWidget);
    expect(find.textContaining('لن نطلب منك رمزاً غير صالح'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('العودة إلى تسجيل الدخول'), findsOneWidget);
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
    expect(find.text('استعادة كلمة المرور غير متاحة حالياً'), findsOneWidget);

    await tester.tap(find.text('العودة إلى تسجيل الدخول'));
    await tester.pumpAndSettle();
    expect(find.text('open recovery'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور غير متاحة حالياً'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
