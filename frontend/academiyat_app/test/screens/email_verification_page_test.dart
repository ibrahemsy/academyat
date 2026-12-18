import 'package:academiyat_app/screens/auth/email_verification_page.dart';
import 'package:academiyat_app/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeEmailVerificationAuthService extends AuthService {
  String? requestedEmail;
  String? confirmedToken;
  Object? requestError;
  Object? confirmError;

  @override
  Future<Map<String, dynamic>> requestEmailVerification({required String email}) async {
    requestedEmail = email;
    if (requestError != null) throw requestError!;
    return {'message': 'إذا كان البريد غير مفعّل فستصلك رسالة تأكيد.'};
  }

  @override
  Future<Map<String, dynamic>> confirmEmailVerification({required String token}) async {
    confirmedToken = token;
    if (confirmError != null) throw confirmError!;
    return {'message': 'تم تأكيد البريد الإلكتروني.'};
  }
}

void main() {
  testWidgets('user can request or resend an email verification link', (tester) async {
    final auth = FakeEmailVerificationAuthService();
    await tester.pumpWidget(MaterialApp(
      home: EmailVerificationPage(
        initialEmail: 'student@example.test',
        authService: auth,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إرسال رابط التأكيد أو إعادة إرساله'));
    await tester.pumpAndSettle();

    expect(auth.requestedEmail, 'student@example.test');
    expect(find.text('إذا كان البريد غير مفعّل فستصلك رسالة تأكيد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('verification deep link confirms token and offers return to login', (tester) async {
    final auth = FakeEmailVerificationAuthService();
    await tester.pumpWidget(MaterialApp(
      home: EmailVerificationPage(
        initialToken: 'one-time-email-token',
        authService: auth,
      ),
    ));
    await tester.pumpAndSettle();

    expect(auth.confirmedToken, 'one-time-email-token');
    expect(find.text('تم تأكيد البريد الإلكتروني بنجاح. يمكنك الآن تسجيل الدخول.'), findsOneWidget);
    expect(find.text('العودة إلى تسجيل الدخول'), findsOneWidget);
    expect(find.text('إرسال رابط التأكيد أو إعادة إرساله'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired verification link shows an actionable error', (tester) async {
    final auth = FakeEmailVerificationAuthService()
      ..confirmError = Exception('رابط التأكيد غير صالح أو منتهي الصلاحية.');
    await tester.pumpWidget(MaterialApp(
      home: EmailVerificationPage(
        initialToken: 'expired-token',
        initialEmail: 'student@example.test',
        authService: auth,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('رابط التأكيد غير صالح أو منتهي الصلاحية.'), findsOneWidget);
    expect(find.text('إرسال رابط التأكيد أو إعادة إرساله'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('root deep-link confirmation can return to the app home', (tester) async {
    final auth = FakeEmailVerificationAuthService();
    await tester.pumpWidget(MaterialApp(
      home: EmailVerificationPage(
        initialToken: 'root-email-token',
        authService: auth,
        onComplete: (_) => const Scaffold(body: Text('Academiyat home')),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('العودة إلى تسجيل الدخول'));
    await tester.pumpAndSettle();

    expect(find.text('Academiyat home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
