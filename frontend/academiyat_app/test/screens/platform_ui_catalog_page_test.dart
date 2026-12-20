import 'package:academiyat_app/screens/catalogue/platform_ui_catalog_page.dart';
import 'package:academiyat_app/screens/catalogue/guest_workspace_preview_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Finder _modulePreviewScrollable() => find.descendant(
      of: find.byKey(const ValueKey('module-preview-scroll')),
      matching: find.byType(Scrollable),
    ).first;

void main() {
  testWidgets('searches the module catalogue and opens a local preview', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));

    expect(find.text('دليل واجهات MY ACADEMY'), findsOneWidget);
    expect(find.text('التحقق من البريد الإلكتروني'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'بنك الأسئلة');
    await tester.pumpAndSettle();
    expect(find.text('بنك الأسئلة'), findsWidgets);
    expect(find.text('التحقق من البريد الإلكتروني'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('بنك الأسئلة').first,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('module-preview-بنك الأسئلة')),
    );
    await tester.pumpAndSettle();
    expect(find.text('نموذج الواجهة'), findsOneWidget);
    expect(find.text('سجلات تجريبية'), findsOneWidget);
  });

  testWidgets('validates and adds then deletes a local module record', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));

    await tester.tap(find.text('التحقق من البريد الإلكتروني'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('module-add-record')),
      180,
      scrollable: _modulePreviewScrollable(),
    );
    await tester.ensureVisible(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();
    expect(find.text('هذا الحقل مطلوب'), findsWidgets);

    final fields = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField));
    await tester.enterText(fields.at(0), 'مستخدم تجريبي');
    await tester.enterText(fields.at(1), 'مكتمل');
    await tester.enterText(fields.at(2), 'تم التحقق');
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();

    expect(find.text('مستخدم تجريبي'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('تعديل في المعاينة').first,
      180,
      scrollable: find.byKey(const ValueKey('module-preview-scroll')),
    );
    await tester.tap(find.byTooltip('تعديل في المعاينة').first);
    await tester.pumpAndSettle();
    final editFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(editFields.at(0), 'مستخدم معدل');
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();
    expect(find.text('مستخدم معدل'), findsOneWidget);
    expect(find.text('تم تحديث السجل في بيانات المعاينة المحلية فقط.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byTooltip('حذف من المعاينة').first,
      180,
      scrollable: find.byKey(const ValueKey('module-preview-scroll')),
    );
    await tester.tap(find.byTooltip('حذف من المعاينة').first);
    await tester.pumpAndSettle();
    expect(find.text('مستخدم معدل'), findsNothing);
    expect(find.text('تم الحذف من بيانات المعاينة المحلية فقط.'), findsOneWidget);
  });
  testWidgets('guest preview opens the shared 33-module catalogue', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();

    expect(find.text('دليل واجهات MY ACADEMY'), findsOneWidget);
    expect(find.text('33 وحدة واجهة · 8 مجموعات'), findsOneWidget);
  });


  testWidgets('all 33 catalogue modules open their preview forms', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const moduleTitles = [
      'التحقق من البريد الإلكتروني',
      'استعادة كلمة المرور',
      'الموافقات والدعوات',
      'الواجبات والمهام',
      'الجدول والحضور',
      'الشهادات والإنجازات',
      'بنك الأسئلة',
      'إدارة الواجبات',
      'الجدول والجلسات',
      'تقييم المتعلمين',
      'إدارة الفروع',
      'الشعب والمجموعات',
      'العروض والخصومات',
      'واجهة المتجر العام',
      'مكتبة الوسائط',
      'طلبات السحب',
      'المحفظة والرصيد',
      'الفواتير والإيصالات',
      'طرق الدفع',
      'الدول والعملات',
      'الأدوار والصلاحيات',
      'سجل التدقيق',
      'الإشعارات والتنبيهات',
      'مركز المساعدة',
      'تواصل معنا',
      'الشروط والخصوصية',
      'إعدادات الحساب',
      'التسجيل وإنشاء الحساب',
      'الجلسة ومستوى الوصول',
      'طلبات الانضمام للأكاديميات',
      'الملف العام للأكاديمية والمدرس',
      'مراجعة الدورات والنشر',
      'تقارير الإيرادات والعمولات',
    ];

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    for (final title in moduleTitles) {
      final moduleCard = find.text(title).first;
      await tester.scrollUntilVisible(
        moduleCard,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final moduleKey = ValueKey('module-preview-${title}');
      await tester.tap(find.byKey(moduleKey));
      await tester.pumpAndSettle();

      expect(find.text('نموذج الواجهة'), findsOneWidget, reason: title);
      expect(find.text('سجلات تجريبية'), findsOneWidget, reason: title);
      expect(tester.takeException(), isNull, reason: title);

      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });


  testWidgets('catalogue and module preview remain usable on a narrow mobile screen', (tester) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final firstModule = find.text('التحقق من البريد الإلكتروني');
    await tester.scrollUntilVisible(
      firstModule,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-preview-التحقق من البريد الإلكتروني')));
    await tester.pumpAndSettle();

    expect(find.text('نموذج الواجهة'), findsOneWidget);
    expect(find.text('سجلات تجريبية'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('module-add-record')),
      180,
      scrollable: find.byKey(const ValueKey('module-preview-scroll')),
    );
    await tester.tap(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('module preview applies email, password and percentage field rules', (tester) async {
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: PlatformUiCatalogPage()));
    await tester.ensureVisible(find.byKey(const ValueKey('module-preview-استعادة كلمة المرور')));
    await tester.tap(find.byKey(const ValueKey('module-preview-استعادة كلمة المرور')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('module-add-record')),
      180,
      scrollable: find.byKey(const ValueKey('module-preview-scroll')),
    );
    await tester.tap(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();

    var fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    expect(tester.widget<TextField>(find.descendant(of: fields.at(0), matching: find.byType(TextField))).keyboardType, TextInputType.emailAddress);
    expect(tester.widget<TextField>(find.descendant(of: fields.at(2), matching: find.byType(TextField))).obscureText, isTrue);

    await tester.enterText(fields.at(0), 'not-an-email');
    await tester.enterText(fields.at(1), '123456');
    await tester.enterText(fields.at(2), 'StrongPass123!');
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً'), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('نموذج الواجهة'))).pop();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('العروض والخصومات'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('العروض والخصومات'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();
    fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    expect(tester.widget<TextField>(find.descendant(of: fields.at(1), matching: find.byType(TextField))).keyboardType, const TextInputType.numberWithOptions(decimal: true, signed: false));
    await tester.enterText(fields.at(0), 'عرض تجريبي');
    await tester.enterText(fields.at(1), '120');
    await tester.enterText(fields.at(2), '31/12/2026');
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل نسبة بين 0 و100'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
