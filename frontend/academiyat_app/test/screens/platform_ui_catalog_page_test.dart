import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/catalogue/platform_ui_catalog_page.dart';

void main() {
  testWidgets('shows all UI module groups and searchable catalogue', (tester) async {
    await tester.view.setPhysicalSize(const Size(1200, 1800));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    expect(find.text('دليل واجهات MY ACADEMY'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
    expect(find.text('مركز المساعدة'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'بنك الأسئلة');
    await tester.pumpAndSettle();
    expect(find.text('بنك الأسئلة'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور'), findsNothing);
  });

  testWidgets('opens a module preview and validates local form fields', (tester) async {
    await tester.view.setPhysicalSize(const Size(1200, 1800));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    await tester.tap(find.text('استعادة كلمة المرور'));
    await tester.pumpAndSettle();

    expect(find.text('نموذج الواجهة'), findsOneWidget);
    await tester.tap(find.text('حفظ تجريبي محلي'));
    await tester.pumpAndSettle();
    expect(find.text('هذا الحقل مطلوب في المعاينة'), findsWidgets);

    await tester.enterText(find.byType(TextFormField).first, 'learner@example.com');
    await tester.enterText(find.byType(TextFormField).last, '123456');
    await tester.tap(find.text('حفظ تجريبي محلي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تم حفظ البيانات في حالة الشاشة الحالية فقط'), findsOneWidget);
  });

  testWidgets('adapts module cards to a narrow phone viewport', (tester) async {
    await tester.view.setPhysicalSize(const Size(390, 844));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    expect(find.text('دليل واجهات MY ACADEMY'), findsOneWidget);
    expect(find.text('إدارة الفروع'), findsOneWidget);
  });
}
