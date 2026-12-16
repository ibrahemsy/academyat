import 'package:academiyat_app/screens/institution/institution_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildPage(Future<List<Map<String, dynamic>>> Function() loader) {
    return MaterialApp(
      home: InstitutionWorkspacePage(loadMemberships: loader),
    );
  }

  testWidgets('shows active institution memberships', (tester) async {
    await tester.pumpWidget(buildPage(() async => [
      {
        'academyId': 'north-campus',
        'academyName': 'أكاديمية الشمال',
        'role': 'academy_admin',
        'status': 'active',
      },
    ]));
    await tester.pumpAndSettle();

    expect(find.text('الأكاديميات التي تديرها'), findsOneWidget);
    expect(find.text('أكاديمية الشمال'), findsOneWidget);
    expect(find.text('north-campus • academy_admin • active'), findsOneWidget);
    
    expect(find.text('فتح مساحة الأكاديميات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty memberships have a useful next action', (tester) async {
    await tester.pumpWidget(buildPage(() async => <Map<String, dynamic>>[]));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد عضويات إدارة أكاديمية لهذا الحساب.'), findsOneWidget);
    expect(find.text('فتح مساحة الأكاديميات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server failures offer retry but do not force login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(
        Exception('تعذر تحميل عضويات المؤسسة (HTTP 503)'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authentication failures offer retry and login', (tester) async {
    await tester.pumpWidget(buildPage(
      () => Future<List<Map<String, dynamic>>>.error(
        Exception('انتهت الجلسة. سجّل الدخول مجدداً.'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('membership list can be refreshed', (tester) async {
    var loads = 0;
    await tester.pumpWidget(buildPage(() async {
      loads++;
      return [
        {'academyId': 'campus-$loads', 'role': 'academy_admin', 'status': 'active'},
      ];
    }));
    await tester.pumpAndSettle();

    expect(find.text('campus-1'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث العضويات'));
    await tester.pumpAndSettle();

    expect(loads, 2);
    expect(find.text('campus-2'), findsOneWidget);
    expect(find.text('campus-1'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
