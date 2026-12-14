import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:academiyat_app/main_demo.dart' as demo;

void main() {
  testWidgets('standalone demo launches directly into the complete role selector', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const demo.MyAcademyDemoApp());

    expect(find.text('مرحباً بك في MY ACADEMY'), findsOneWidget);
    expect(find.text('الدخول كـ زائر'), findsOneWidget);
    expect(find.text('الدخول كـ المدير العام'), findsOneWidget);
    expect(find.text('الدخول كـ المدرّس الخصوصي'), findsOneWidget);
    expect(find.text('الدخول كـ مسؤول الشهادات'), findsOneWidget);
    expect(find.text('الدخول كـ الشريك والجهة الراعية'), findsOneWidget);
    expect(find.textContaining('لا ترتبط بخدمات الدفع أو الخادم'), findsOneWidget);

    await tester.tap(find.text('الدخول كـ زائر'));
    await tester.pumpAndSettle();
    expect(find.text('أنت الآن تستعرض: زائر · وضع تجريبي للقراءة والتجربة'), findsOneWidget);
  });
}
