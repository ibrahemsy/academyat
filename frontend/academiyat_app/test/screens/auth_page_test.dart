import 'package:academiyat_app/screens/auth/auth_page.dart';
import 'package:academiyat_app/services/auth_service.dart';
import 'package:academiyat_app/services/guest_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthService extends AuthService {
  _FakeAuthService({this.loginError});

  final String? loginError;
  String? loggedInEmail;
  String? registeredEmail;
  String? registeredName;
  String? registeredAcademy;
  int logoutCalls = 0;

  @override
  Future<bool> get isLoggedIn async => false;

  @override
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    if (loginError != null) throw Exception(loginError);
    loggedInEmail = email.trim();
    return {'accessToken': 'test-token'};
  }

  @override
  Future<Map<String, dynamic>> registerStudent({
    required String email,
    required String password,
    required String displayName,
    String? academyId,
  }) async {
    registeredEmail = email.trim();
    registeredName = displayName.trim();
    registeredAcademy = academyId;
    return {'accessToken': 'test-token'};
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

Future<void> _openAuthPage(
  WidgetTester tester,
  AuthService service,
) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AuthPage(authService: service),
            ),
          ),
          child: const Text('open-auth'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open-auth'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(GuestMode.leave);

  testWidgets('login validates through service and closes on success',
      (tester) async {
    final service = _FakeAuthService();
    await _openAuthPage(tester, service);

    await tester.enterText(find.byType(TextField).at(0), ' learner@example.com ');
    await tester.enterText(find.byType(TextField).at(1), 'StrongPassword123!');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();

    expect(service.loggedInEmail, 'learner@example.com');
    expect(find.text('open-auth'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login failure is shown without leaving the form',
      (tester) async {
    final service = _FakeAuthService(loginError: 'بيانات الدخول غير صحيحة.');
    await _openAuthPage(tester, service);

    await tester.enterText(find.byType(TextField).at(0), 'wrong@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'wrong-password');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();

    expect(find.text('بيانات الدخول غير صحيحة.'), findsOneWidget);
    expect(find.text('الدخول كزائر واستكشاف التطبيق'), findsOneWidget);
    expect(find.text('open-auth'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration requires display name and academy code',
      (tester) async {
    final service = _FakeAuthService();
    await _openAuthPage(tester, service);

    await tester.tap(find.text('إنشاء حساب أو الانضمام لأكاديمية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل الاسم المعروض.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'متعلم تجريبي');
    await tester.tap(find.text('إنشاء الحساب'));
    await tester.pumpAndSettle();
    expect(find.text('رمز الأكاديمية مطلوب لإرسال طلب الانضمام.'), findsOneWidget);
    expect(service.registeredEmail, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest entry enables read-only visitor mode',
      (tester) async {
    final service = _FakeAuthService();
    await _openAuthPage(tester, service);

    await tester.tap(find.text('الدخول كزائر واستكشاف التطبيق'));
    await tester.pumpAndSettle();

    expect(GuestMode.isEnabled, isTrue);
    expect(find.text('open-auth'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
