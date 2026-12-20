import 'package:academiyat_app/screens/admin/admin_dashboard_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('institution creation validates the initial owner and localized names',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    expect(find.text('إدارة المؤسسات التعليمية'), findsOneWidget);
    expect(find.text('عرض المؤسسات وتعليقها وإعادة تفعيلها وأرشفتها'), findsOneWidget);

    final button = find.text('إنشاء المؤسسة وتعيين المالك');
    await tester.scrollUntilVisible(
      button,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(
      find.text('أدخل رمز المؤسسة واسمها باللغتين وبريد مالك المؤسسة.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('academy creation validates required Arabic and English names',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    final button = find.text('إنشاء الأكاديمية');
    await tester.scrollUntilVisible(
      button,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('أدخل رمز الأكاديمية والاسم بالعربية والإنجليزية.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('course creation validates identity and localized titles',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1100);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    final button = find.text('إنشاء الدورة');
    await tester.scrollUntilVisible(
      button,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(
      find.text('أدخل رمز الأكاديمية ورمز الدورة والعنوان بالعربية والإنجليزية.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
