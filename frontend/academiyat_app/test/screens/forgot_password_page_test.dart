import 'package:academiyat_app/screens/auth/forgot_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('recovery preview validates email, code and matching strong passwords', (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ForgotPasswordPage()));
    expect(find.text('استعادة كلمة المرور'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل البريد الإلكتروني.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-email')), 'not-an-email');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-email')), 'learner@example.com');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('رمز التحقق'), findsWidgets);
    expect(find.textContaining('هذه معاينة واجهة فقط.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-code')), '123');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('أدخل رمزاً مكوّناً من 6 أرقام.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-code')), '123456');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('forgot-password-new')), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byKey(const ValueKey('forgot-password-new'))).obscureText, isTrue);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-new')), 'StrongPass123!');
    await tester.enterText(find.byKey(const ValueKey('forgot-password-confirm')), 'DifferentPass123!');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('كلمتا المرور غير متطابقتين.'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-password-confirm')), 'StrongPass123!');
    await tester.tap(find.byKey(const ValueKey('forgot-password-submit')));
    await tester.pumpAndSettle();
    expect(find.text('اكتملت معاينة خطوات الاستعادة محلياً.'), findsOneWidget);
    expect(find.text('لم يتم تغيير كلمة المرور الفعلية.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
