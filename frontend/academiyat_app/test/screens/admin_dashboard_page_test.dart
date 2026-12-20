import 'package:academiyat_app/screens/admin/admin_dashboard_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('institution creation validates the initial owner and localized names',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 5200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    expect(find.text('إدارة المؤسسات التعليمية'), findsOneWidget);
    expect(find.text('عرض المؤسسات وتعليقها وإعادة تفعيلها وأرشفتها'), findsOneWidget);

    final button = find.byKey(const ValueKey('admin-create-institution'));
    await tester.ensureVisible(button);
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
    tester.view.physicalSize = const Size(1280, 5200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('admin-create-academy'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('أدخل رمز الأكاديمية والاسم بالعربية والإنجليزية.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('course creation requires a target language for language courses',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 5200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    final fields = <String, String>{
      'admin-course-academy': 'academy-1',
      'admin-course-id': 'turkish_a1',
      'admin-course-title-ar': 'التركية للمبتدئين',
      'admin-course-title-en': 'Turkish for beginners',
    };
    for (final entry in fields.entries) {
      final field = find.byKey(ValueKey(entry.key));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }

    final learningKind = find.byKey(const ValueKey('admin-course-learning-kind'));
    await tester.ensureVisible(learningKind);
    await tester.tap(learningKind);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعلم اللغات').last);
    await tester.pumpAndSettle();

    final instructionLocales = find.byKey(const ValueKey('admin-course-instruction-locales'));
    await tester.ensureVisible(instructionLocales);
    await tester.enterText(instructionLocales, 'ar,en');
    final submit = find.byKey(const ValueKey('admin-create-course'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(
      find.text('دورات تعلم اللغات تحتاج إلى لغة مستهدفة واحدة على الأقل.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('course creation validates identity and localized titles',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 5200);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(home: AdminDashboardPage()));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('admin-create-course'));
    await tester.ensureVisible(button);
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
