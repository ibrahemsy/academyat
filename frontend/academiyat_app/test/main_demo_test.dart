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

  testWidgets('mobile layout can reach and open the final role without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const demo.MyAcademyDemoApp());
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final finalRole = find.text('الدخول كـ الشريك والجهة الراعية');
    await tester.ensureVisible(finalRole);
    await tester.pumpAndSettle();
    expect(finalRole, findsOneWidget);

    await tester.tap(finalRole);
    await tester.pumpAndSettle();
    expect(find.text('أنت الآن تستعرض: الشريك والجهة الراعية · وضع تجريبي للقراءة والتجربة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all 19 demo roles can be opened and switched without login', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const roles = [
      'زائر',
      'المدير العام',
      'مدير الأكاديمية',
      'المدرّس',
      'المدرّس الخصوصي',
      'المدرّب',
      'الطالب',
      'المؤسسة التعليمية',
      'صانع المحتوى',
      'ولي الأمر',
      'المشرف الأكاديمي',
      'موظف القبول والتسجيل',
      'المسؤول المالي',
      'مشرف المحتوى',
      'الدعم الفني وخدمة المستخدمين',
      'مشرف الاختبارات',
      'مدير الموارد البشرية',
      'مسؤول الشهادات',
      'الشريك والجهة الراعية',
    ];

    await tester.pumpWidget(const demo.MyAcademyDemoApp());
    for (final role in roles) {
      final entry = find.text('الدخول كـ $role');
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(
        find.text('أنت الآن تستعرض: $role · وضع تجريبي للقراءة والتجربة'),
        findsOneWidget,
      );
      expect(find.text('تغيير الدور'), findsOneWidget);

      await tester.tap(find.text('تغيير الدور'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

}
