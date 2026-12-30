import 'package:academiyat_app/screens/admin/academy_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('active academy memberships open role-specific workspace tools',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: AcademyWorkspacePage(loadMemberships: () async => [
        {'academyId': 'tech', 'role': 'academy_admin', 'status': 'active'},
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مساحة عمل الأكاديميات'), findsOneWidget);
    expect(find.text('tech'), findsOneWidget);
    expect(find.text('academy_admin • active'), findsOneWidget);

    await tester.tap(find.text('tech'));
    await tester.pumpAndSettle();

    expect(find.text('أدوات الأكاديمية — tech'), findsOneWidget);
    expect(find.text('الدور: academy_admin'), findsOneWidget);
    expect(find.text('البرامج والدورات والمستويات'), findsOneWidget);
    expect(find.text('طلاب الأكاديمية وتقدمهم'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty membership list shows an informative state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AcademyWorkspacePage(loadMemberships: () async => []),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد عضويات أكاديمية نشطة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('active memberships without an academy id are not actionable',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AcademyWorkspacePage(loadMemberships: () async => [
        {'academyId': '  ', 'role': 'academy_admin', 'status': 'active'},
        {'role': 'academy_admin', 'status': 'active'},
        {'academyId': 'valid', 'role': 'academy_admin', 'status': 'active'},
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('valid'), findsOneWidget);
    expect(find.text('academy_admin • active'), findsOneWidget);
    expect(find.text('لا توجد عضويات أكاديمية نشطة.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('academy membership list can recover after a temporary error',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: AcademyWorkspacePage(loadMemberships: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل العضويات.');
        return [
          {'academyId': 'recovered', 'role': 'teacher', 'status': 'active'},
        ];
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل العضويات.'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('recovered'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('non-admin membership receives a clear view-only tools state',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AcademyToolsPage(
        academyId: 'technology',
        role: 'instructor',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أدوات الأكاديمية — technology'), findsOneWidget);
    expect(
      find.text('لا تتوفر أدوات إدارة لهذه العضوية. يمكنك التواصل مع مدير الأكاديمية لتحديد الصلاحيات المناسبة.'),
      findsOneWidget,
    );
    expect(find.text('مراجعة طلبات الدفع'), findsNothing);
    expect(find.text('البرامج والدورات والمستويات'), findsNothing);
    expect(tester.takeException(), isNull);
  });

}
