import 'package:academiyat_app/screens/catalogue/guest_workspace_preview_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows demo entry points for the platform roles without login', (tester) async {
    await tester.view.setPhysicalSize(const Size(1200, 1000));
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    expect(find.text('مرحباً بك في MY ACADEMY'), findsOneWidget);
    expect(find.text('الدخول كـ المدير العام'), findsOneWidget);
    expect(find.text('الدخول كـ المدرّس الخصوصي'), findsOneWidget);
    expect(find.text('الدخول كـ الطالب'), findsOneWidget);
    expect(find.text('بيانات العرض لا تمثل حسابات أو سجلات حقيقية، ولا ترتبط بخدمات الدفع أو الخادم.'), findsOneWidget);
  });

  testWidgets('opens the private teacher demo workspace without authentication', (tester) async {
    await tester.view.setPhysicalSize(const Size(1200, 1000));
    await tester.view.set devicePixelRatio(1);
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.text('الدخول كـ المدرّس الخصوصي'));
    await tester.pumpAndSettle();

    expect(find.text('لوحة المدرّس الخصوصي'), findsOneWidget);
    expect(find.text('حساب افتراضي للمعاينة'), findsOneWidget);
  });

  testWidgets('opens sample lesson and interactive demo quiz', (tester) async {
    await tester.view.setPhysicalSize(const Size(1200, 1000));
    await tester.view.set devicePixelRatio(1);
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();

    expect(find.text('شرح الدرس'), findsOneWidget);
    expect(find.text('اختبر فهمك'), findsOneWidget);
    expect(find.text('تحقق من الإجابة'), findsOneWidget);
  });
}
