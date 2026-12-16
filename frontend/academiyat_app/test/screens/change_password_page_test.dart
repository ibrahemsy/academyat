import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../lib/screens/auth/change_password_page.dart';

void main() {
  Widget buildPage({ChangePasswordAction? action}) {
    return MaterialApp(home: ChangePasswordPage(changePassword: action));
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

    expect(find.text('كلمة المرور يجب أن تتكون من 12 محرفاً على الأقل.'), findsOneWidget);
  });

  testWidgets('submits valid values and clears fields on success', (tester) async {
    String? submittedCurrent;
    String? submittedNew;
    await tester.pumpWidget(buildPage(action: (current, next) async {
      submittedCurrent = current;
      submittedNew = next;
    }));
    await tester.enterText(find.byType(TextField).at(0), 'old-password');
    await tester.enterText(find.byType(TextField).at(1), 'new-password-123');
    await tester.enterText(find.byType(TextField).at(2), 'new-password-123');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(submittedCurrent, 'old-password');
    expect(submittedNew, 'new-password-123');
    expect(find.text('تم تغيير كلمة المرور بنجاح.'), findsOneWidget);
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.controller!.text, isEmpty);
    }
  });
}
