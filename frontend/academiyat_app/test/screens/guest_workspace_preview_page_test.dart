import 'package:academiyat_app/main_demo.dart';
import 'package:academiyat_app/screens/catalogue/guest_workspace_preview_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('learner courses section shows progress list only once', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();

    expect(find.text('متابعة التعلم'), findsOneWidget);
    expect(find.text('الدورات والبرامج التجريبية'), findsNothing);
    expect(find.text('أساسيات الحاسوب'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('standalone demo app boots directly into the guest role selector', (tester) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MyAcademyDemoApp());

    expect(find.byType(GuestWorkspacePreviewPage), findsOneWidget);
    expect(find.text('مرحباً بك في MY ACADEMY'), findsOneWidget);
    expect(find.text('اختر طريقة الاستعراض'), findsOneWidget);
    expect(find.text('الدخول كـ الطالب'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows demo entry points for the platform roles without login', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    expect(find.text('مرحباً بك في MY ACADEMY'), findsOneWidget);
    expect(find.text('الدخول كـ المدير العام'), findsOneWidget);
    expect(find.text('الدخول كـ المدرّس الخصوصي'), findsOneWidget);
    expect(find.text('الدخول كـ الطالب'), findsOneWidget);
    expect(find.text('الدخول كـ مشرف الاختبارات'), findsOneWidget);
    expect(find.text('الدخول كـ مسؤول الشهادات'), findsOneWidget);
    expect(find.text('الدخول كـ الشريك والجهة الراعية'), findsOneWidget);
    expect(find.text('بيانات العرض لا تمثل حسابات أو سجلات حقيقية، ولا ترتبط بخدمات الدفع أو الخادم.'), findsOneWidget);
  });

  testWidgets('opens the private teacher demo workspace without authentication', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.text('الدخول كـ المدرّس الخصوصي'));
    await tester.pumpAndSettle();

    expect(find.text('لوحة المدرّس الخصوصي'), findsWidgets);
    expect(find.text('حساب افتراضي للمعاينة'), findsOneWidget);
  });

  testWidgets('opens sample lesson and interactive demo quiz', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();

    expect(find.text('شرح الدرس'), findsOneWidget);
    expect(find.text('اختبر فهمك'), findsOneWidget);
    expect(find.text('تحقق من الإجابة'), findsOneWidget);
  });
  testWidgets('opens synthetic finance and person details without sending data', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.text('الدخول كـ المسؤول المالي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلب شراء دورة Excel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('هذه تفاصيل افتراضية للمعاينة فقط'), findsOneWidget);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الدخول كـ المدرّس'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سارة أحمد'));
    await tester.pumpAndSettle();
    expect(find.text('سارة أحمد'), findsWidgets);
    expect(find.textContaining('تفاصيل افتراضية للمعاينة فقط'), findsOneWidget);
  });

  testWidgets('all 19 role entry buttons open their matching demo workspace', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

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

    for (final role in roles) {
      final roleEntry = find.text('الدخول كـ $role');
      await tester.scrollUntilVisible(
        roleEntry,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(roleEntry);
      await tester.pumpAndSettle();
      expect(find.text('أنت الآن تستعرض: $role · وضع تجريبي للقراءة والتجربة'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('compact layout exposes horizontally scrollable section navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    final studentEntry = find.text('الدخول كـ الطالب');
    await tester.scrollUntilVisible(
      studentEntry,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guest-role-entry-student')));
    await tester.pumpAndSettle();
    expect(find.text('لوحة التعلم'), findsWidgets);
    expect(find.byType(ChoiceChip), findsWidgets);
  });

  testWidgets('validates and submits the admissions demo form locally', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ موظف القبول والتسجيل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طلبات التسجيل').first);
    await tester.pumpAndSettle();
    expect(find.text('نموذج تسجيل تجريبي'), findsOneWidget);
    await tester.tap(find.text('إرسال طلب التسجيل التجريبي'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل اسماً صحيحاً'), findsOneWidget);
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('demo-registration-name')), 'سارة أحمد');
    await tester.enterText(find.byKey(const Key('demo-registration-email')), 'invalid-email');
    await tester.tap(find.text('إرسال طلب التسجيل التجريبي'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('demo-registration-email')), 'sara@example.com');
    await tester.tap(find.text('أوافق على إرسال طلب تجريبي محلي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إرسال طلب التسجيل التجريبي'));
    await tester.pumpAndSettle();
    expect(find.text('اكتمل الإرسال التجريبي'), findsOneWidget);
    expect(find.textContaining('لم تُرسل أي بيانات إلى الخادم'), findsOneWidget);
  });


  testWidgets('opens the complete platform UI catalogue from guest preview', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();
    expect(find.text('دليل واجهات MY ACADEMY'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور'), findsOneWidget);
    expect(find.text('مركز المساعدة'), findsOneWidget);
    expect(find.text('الدول والعملات'), findsOneWidget);
    expect(find.text('التسجيل وإنشاء الحساب'), findsOneWidget);
    expect(find.text('مراجعة الدورات والنشر'), findsOneWidget);
    expect(find.textContaining('33 وحدة واجهة'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'الخصوصية');
    await tester.pumpAndSettle();
    expect(find.text('الشروط والخصوصية'), findsOneWidget);
    expect(find.text('استعادة كلمة المرور'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'لا توجد واجهة بهذا الاسم');
    await tester.pumpAndSettle();
    expect(find.text('لا توجد واجهات مطابقة للبحث.'), findsOneWidget);
  });

  testWidgets('all 33 UI catalogue modules open a usable local preview', (tester) async {
    tester.view.physicalSize = const Size(1440, 3000);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();

    const moduleTitles = [
      'التحقق من البريد الإلكتروني',
      'استعادة كلمة المرور',
      'الموافقات والدعوات',
      'التسجيل وإنشاء الحساب',
      'الجلسة ومستوى الوصول',
      'طلبات الانضمام للأكاديميات',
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
      'الملف العام للأكاديمية والمدرس',
      'مراجعة الدورات والنشر',
      'مكتبة الوسائط',
      'طلبات السحب',
      'المحفظة والرصيد',
      'الفواتير والإيصالات',
      'طرق الدفع',
      'الدول والعملات',
      'الأدوار والصلاحيات',
      'سجل التدقيق',
      'تقارير الإيرادات والعمولات',
      'الإشعارات والتنبيهات',
      'مركز المساعدة',
      'تواصل معنا',
      'الشروط والخصوصية',
      'إعدادات الحساب',
    ];

    for (final title in moduleTitles) {
      final tile = find.text(title).first;
      await tester.scrollUntilVisible(
        tile,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('نموذج الواجهة'), findsOneWidget, reason: title);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('module preview searches and manages local records then validates its form', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('استعادة كلمة المرور'));
    await tester.pumpAndSettle();

    expect(find.text('نموذج الواجهة'), findsOneWidget);
    final search = find.byKey(const ValueKey('module-record-search'));
    await tester.enterText(search, 'مثال 1');
    await tester.pumpAndSettle();
    expect(find.text('مثال 1 — البريد الإلكتروني'), findsOneWidget);
    expect(find.textContaining('مثال 2'), findsNothing);

    await tester.tap(find.byTooltip('حذف من المعاينة').first);
    await tester.pumpAndSettle();
    expect(find.text('مثال 1 — البريد الإلكتروني'), findsNothing);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('module-add-record')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();
    expect(find.text('هذا الحقل مطلوب'), findsWidgets);

    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(dialogFields.at(0), 'learner@example.com');
    await tester.enterText(dialogFields.at(1), '123456');
    await tester.enterText(dialogFields.at(2), 'NewPassword123');
    await tester.tap(find.text('إضافة محلية'));
    await tester.pumpAndSettle();
    expect(find.text('learner@example.com'), findsOneWidget);

    await tester.tap(find.text('حفظ تجريبي محلي'));
    await tester.pumpAndSettle();
    expect(find.text('هذا الحقل مطلوب'), findsWidgets);
    final formFields = find.byType(TextFormField);
    await tester.enterText(formFields.at(0), 'learner@example.com');
    await tester.enterText(formFields.at(1), '123456');
    await tester.enterText(formFields.at(2), 'NewPassword123');
    await tester.tap(find.text('حفظ تجريبي محلي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تم حفظ البيانات في حالة الشاشة الحالية فقط'), findsOneWidget);
  });


  testWidgets('demo quiz reports incorrect and correct answers and resets feedback', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الشاشة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحقق من الإجابة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('حاول مرة أخرى'), findsOneWidget);

    await tester.tap(find.text('وحدة المعالجة المركزية'));
    await tester.pumpAndSettle();
    expect(find.textContaining('حاول مرة أخرى'), findsNothing);
    await tester.tap(find.text('تحقق من الإجابة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('إجابة صحيحة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('learner can return from lesson detail to the course list and open another course', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();
    expect(find.text('مقدمة إلى الحاسوب'), findsOneWidget);
    await tester.tap(find.text('العودة إلى الواجهة'));
    await tester.pumpAndSettle();
    expect(find.text('متابعة التعلم'), findsOneWidget);

    await tester.tap(find.text('مبادئ البرمجة بلغة Python'));
    await tester.pumpAndSettle();
    expect(find.text('المتغيرات في Python'), findsOneWidget);
    expect(find.textContaining('محتوى تعليمي افتراضي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('switching courses resets the previous lesson quiz selection and feedback', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الشاشة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تحقق من الإجابة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('حاول مرة أخرى'), findsOneWidget);

    await tester.tap(find.text('العودة إلى الواجهة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Microsoft Word'));
    await tester.pumpAndSettle();

    expect(find.text('التعرف على واجهة Word'), findsOneWidget);
    expect(find.textContaining('حاول مرة أخرى'), findsNothing);
    expect(
      tester.widgetList<RadioListTile<String>>(find.byType(RadioListTile<String>))
          .every((tile) => tile.groupValue == null),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });


  testWidgets('demo lesson detail exposes its objectives, explanation and video placeholder', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دوراتي').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();

    expect(find.text('مقدمة إلى الحاسوب'), findsOneWidget);
    expect(find.text('أهداف الدرس'), findsOneWidget);
    expect(find.text('شرح الدرس'), findsOneWidget);
    expect(find.text('اختبر فهمك'), findsOneWidget);
    expect(find.text('مشغل فيديو تجريبي · لا يوجد بث فعلي'), findsOneWidget);
    expect(find.textContaining('يستقبل البيانات ويعالجها'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('guest course catalogue displays course cards and opens a course lesson', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ زائر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الدورات'));
    await tester.pumpAndSettle();

    expect(find.text('الدورات والبرامج التجريبية'), findsOneWidget);
    expect(find.text('عناصر الدورات التجريبية'), findsNothing);
    expect(find.text('أساسيات الحاسوب'), findsOneWidget);
    expect(find.text('Excel وتحليل البيانات'), findsOneWidget);

    await tester.tap(find.text('أساسيات الحاسوب'));
    await tester.pumpAndSettle();
    expect(find.text('مقدمة إلى الحاسوب'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('student certificate and payment sections show relevant demo records', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ الطالب'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('الشهادات'));
    await tester.pumpAndSettle();
    expect(find.text('شهادة أساسيات الحاسوب'), findsOneWidget);

    await tester.tap(find.text('طلباتي ومدفوعاتي'));
    await tester.pumpAndSettle();
    expect(find.text('طلب دورة Excel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('parent teacher-contact section displays the teacher contact records', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.text('الدخول كـ ولي الأمر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('التواصل مع المدرسين'));
    await tester.pumpAndSettle();

    expect(find.text('سجلات أشخاص افتراضية'), findsOneWidget);
    expect(find.text('أحمد يوسف'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('every section in all 19 role workspaces opens without framework errors', (tester) async {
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

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    for (final entry in roleSections.entries) {
      final roleEntry = find.text('الدخول كـ ${entry.key}');
      await tester.ensureVisible(roleEntry);
      await tester.tap(roleEntry);
      await tester.pumpAndSettle();

      for (final section in entry.value) {
        final sectionEntry = find.text(section).first;
        await tester.scrollUntilVisible(
          sectionEntry,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(sectionEntry);
        await tester.pumpAndSettle();
        expect(find.text(section), findsWidgets);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();
    }
  });


  testWidgets('module preview edits a synthetic record locally', (tester) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('استعادة كلمة المرور'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('تعديل في المعاينة').first);
    await tester.pumpAndSettle();

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.at(0), 'edited@example.com');
    await tester.enterText(fields.at(1), '654321');
    await tester.enterText(fields.at(2), 'ChangedPassword123');
    await tester.tap(find.text('حفظ التعديل'));
    await tester.pumpAndSettle();

    expect(find.text('edited@example.com'), findsOneWidget);
    expect(find.textContaining('654321'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('compact mobile workspace navigates through horizontal section chips', (tester) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));
    final studentRole = find.text('الدخول كـ الطالب');
    await tester.scrollUntilVisible(
      studentRole,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('guest-role-entry-student')));
    await tester.pumpAndSettle();

    expect(find.text('لوحة التعلم'), findsWidgets);
    final sectionNavigation = find.byKey(
      const ValueKey('guest-section-navigation'),
    );
    await tester.drag(sectionNavigation, const Offset(900, 0));
    await tester.pumpAndSettle();
    final certificatesChip = find.byKey(
      const ValueKey('guest-section-chip-الشهادات'),
    );
    await tester.scrollUntilVisible(
      certificatesChip,
      140,
      scrollable: find.descendant(
        of: sectionNavigation,
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.tap(certificatesChip);
    await tester.pumpAndSettle();

    expect(find.text('شهادة أساسيات الحاسوب'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('mobile role picker scrolls and opens a workspace without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: GuestWorkspacePreviewPage()));

    expect(find.text('مرحباً بك في MY ACADEMY'), findsOneWidget);
    final studentRole = find.text('الدخول كـ الطالب');
    await tester.scrollUntilVisible(
      studentRole,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('guest-role-entry-student')));
    await tester.pumpAndSettle();

    expect(find.text('لوحة التعلم'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

}
