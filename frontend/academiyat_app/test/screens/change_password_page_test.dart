import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../lib/screens/auth/change_password_page.dart';
import '../../lib/services/auth_service.dart';

class _FakeAuthService extends AuthService {
  int clearCalls = 0;

  @override
  Future<void> clearToken() async {
    clearCalls++;
  }
}

void main() {
  Widget buildPage({ChangePasswordAction? action, AuthService? authService}) {
    return MaterialApp(
      home: ChangePasswordPage(changePassword: action, authService: authService),
    );
  }

  testWidgets('requires the current password before submitting', (tester) async {
    await tester.pumpWidget(buildPage(action: (_, __) async {}));
    await tester.tap(find.text('حفظ'));
    await tester.pump();

    expect(find.text('أدخل كلمة المرور الحالية.'), findsOneWidget);
  });

  testWidgets('rejects a confirmation that does not match', (tester) async {
    await tester.pumpWidget(buildPage(action: (_, __) async {}));
    await tester.enterText(find.byType(TextField).at(0), 'old-password');
    await tester.enterText(find.byType(TextField).at(1), 'NewPassword123!');
    await tester.enterText(find.byType(TextField).at(2), 'different-password');
    await tester.tap(find.text('حفظ'));
    await tester.pump();

    expect(find.text('تأكيد كلمة المرور غير مطابق.'), findsOneWidget);
  });

  testWidgets('rejects a new password shorter than twelve characters', (tester) async {
    await tester.pumpWidget(buildPage(action: (_, __) async {}));
    await tester.enterText(find.byType(TextField).at(0), 'old-password');
    await tester.enterText(find.byType(TextField).at(1), '12345678901');
    await tester.enterText(find.byType(TextField).at(2), '12345678901');
    await tester.tap(find.text('حفظ'));
    await tester.pump();

    expect(find.text('يجب أن تكون كلمة المرور بين 12 و256 محرفاً.'), findsOneWidget);
  });

  testWidgets('submits valid values and clears fields on success', (tester) async {
    String? submittedCurrent;
    String? submittedNew;
    final auth = _FakeAuthService();
    await tester.pumpWidget(buildPage(authService: auth, action: (current, next) async {
      submittedCurrent = current;
      submittedNew = next;
    }));
    await tester.enterText(find.byType(TextField).at(0), 'old-password');
    await tester.enterText(find.byType(TextField).at(1), 'NewPassword123!');
    await tester.enterText(find.byType(TextField).at(2), 'NewPassword123!');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(submittedCurrent, 'old-password');
    expect(submittedNew, 'NewPassword123!');
    expect(find.text('تم تغيير كلمة المرور بنجاح. سجّل الدخول مجدداً.'), findsOneWidget);
    expect(auth.clearCalls, 1);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
  });
}
