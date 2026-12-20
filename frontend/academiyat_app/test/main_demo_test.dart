import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:academiyat_app/main_demo.dart' as demo;

void main() {
  testWidgets('standalone demo launches directly into the complete role selector', (tester) async {
    tester.view.physicalSize = const Size(1280, 1800);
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
    expect(find.text('بيانات العرض لا تمثل حسابات أو سجلات حقيقية، ولا ترتبط بخدمات الدفع أو الخادم.'), findsOneWidget);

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
    tester.view.physicalSize = const Size(1280, 1800);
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


  testWidgets('every section in every demo role opens without a Flutter exception', (tester) async {
    tester.view.physicalSize = const Size(1440, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const roleSections = <String, List<String>>{
      'زائر': ['الرئيسية', 'الأكاديميات', 'الدورات', 'الدروس التجريبية'],
      'المدير العام': ['لوحة المؤشرات', 'الأكاديميات', 'المستخدمون والأدوار', 'طلبات الانضمام', 'المدفوعات', 'الاشتراكات والعمولات', 'التقارير', 'الإعدادات'],
      'مدير الأكاديمية': ['لوحة الأكاديمية', 'البرامج والدورات', 'المدرسون والمدربون', 'الطلاب والتسجيلات', 'طلبات الدفع', 'العروض والأسعار', 'التقارير'],
      'المدرّس': ['لوحة المدرّس', 'دوراتي', 'الطلاب', 'الدروس والمحتوى', 'الواجبات', 'الاختبارات والنتائج', 'الحضور والجدول'],
      'المدرّس الخصوصي': ['لوحة المدرّس الخصوصي', 'طلابي', 'الحصص والمواعيد', 'البرامج الفردية', 'الواجبات والتقييم', 'الرسائل'],
      'المدرّب': ['لوحة المدرّب', 'البرامج التدريبية', 'المتدربون', 'الجلسات المباشرة', 'الحضور والتقييم', 'الشهادات'],
      'الطالب': ['لوحة التعلم', 'دوراتي', 'كتالوج الدورات', 'الواجبات والاختبارات', 'التقدم والإنجاز', 'طلباتي ومدفوعاتي', 'الشهادات'],
      'المؤسسة التعليمية': ['لوحة المؤسسة', 'الفروع والأكاديميات', 'الكوادر التعليمية', 'الطلاب', 'البرامج والتسجيلات', 'المالية والتقارير'],
      'صانع المحتوى': ['مساحة المنشئ', 'محتواي ودوراتي', 'القنوات والقوائم', 'الاختبارات', 'الإحصاءات والمشاهدات', 'الأرباح وطلبات السحب'],
      'ولي الأمر': ['لوحة ولي الأمر', 'الأبناء', 'التقدم والنتائج', 'الحضور والجدول', 'التواصل مع المدرسين'],
      'المشرف الأكاديمي': ['لوحة الإشراف', 'البرامج والمناهج', 'المدرسون', 'جودة التعليم', 'الزيارات والتقييم', 'التقارير'],
      'موظف القبول والتسجيل': ['لوحة القبول', 'طلبات التسجيل', 'ملفات الطلاب', 'الشعب والمجموعات', 'التحويلات', 'الوثائق'],
      'المسؤول المالي': ['لوحة المالية', 'الفواتير', 'المدفوعات', 'العمولات والمستحقات', 'طلبات السحب', 'التقارير المالية'],
      'مشرف المحتوى': ['لوحة مراجعة المحتوى', 'مراجعة الدورات', 'مراجعة الدروس', 'البلاغات', 'الناشرون', 'سجل المراجعة'],
      'الدعم الفني وخدمة المستخدمين': ['لوحة الدعم', 'تذاكر الدعم', 'المستخدمون', 'الأسئلة الشائعة', 'سجل المعالجة'],
      'مشرف الاختبارات': ['لوحة الاختبارات', 'بنك الأسئلة', 'الاختبارات المنشورة', 'محاولات الطلاب', 'النتائج والتحليلات', 'اعتراضات التقييم'],
      'مدير الموارد البشرية': ['لوحة الموارد البشرية', 'ملفات الموظفين', 'المدرسون والمدربون', 'العقود والتكليفات', 'التدريب والتطوير', 'تقارير الكادر'],
      'مسؤول الشهادات': ['لوحة الشهادات', 'طلبات الإصدار', 'الشهادات الصادرة', 'التحقق من الشهادات', 'قوالب الشهادات', 'سجل الإصدارات'],
      'الشريك والجهة الراعية': ['لوحة الشراكة', 'البرامج المدعومة', 'المستفيدون', 'الميزانيات التوضيحية', 'تقارير الأثر', 'الاتفاقيات'],
    };

    await tester.pumpWidget(const demo.MyAcademyDemoApp());
    for (final role in roleSections.entries) {
      final roleEntry = find.text('الدخول كـ ${role.key}');
      await tester.ensureVisible(roleEntry);
      await tester.tap(roleEntry);
      await tester.pumpAndSettle();

      for (final section in role.value) {
        final navigationItem = find.text(section).first;
        await tester.ensureVisible(navigationItem);
        await tester.tap(navigationItem);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${role.key} / $section');
      }

      await tester.tap(find.text('تغيير الدور'));
      await tester.pumpAndSettle();
    }
  });


  testWidgets('role sections show domain-specific demo records instead of generic placeholders', (tester) async {
    tester.view.physicalSize = const Size(1280, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const demo.MyAcademyDemoApp());

    await tester.tap(find.text('الدخول كـ المدير العام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلبات الانضمام'));
    await tester.pumpAndSettle();
    expect(find.text('طلب انضمام أكاديمية الشام'), findsOneWidget);
    expect(find.text('طلب انضمام معهد المستقبل'), findsOneWidget);

    await tester.tap(find.text('تغيير الدور'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الدخول كـ مشرف الاختبارات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بنك الأسئلة'));
    await tester.pumpAndSettle();
    expect(find.text('أسئلة أساسيات الحاسوب'), findsOneWidget);
    expect(find.text('أسئلة Python'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
