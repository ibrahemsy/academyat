import 'package:academiyat_app/screens/admin/academy_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('academy_admin sees academy management tools', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AcademyToolsPage(academyId: 'academy-a', role: 'academy_admin'),
    ));

    expect(find.text('مراجعة طلبات الدفع'), findsOneWidget);
    expect(find.text('إسناد المدرّسين إلى الدورات'), findsOneWidget);
    expect(find.text('البرامج والدورات والمستويات'), findsOneWidget);
    expect(find.text('طلاب الأكاديمية وتقدمهم'), findsOneWidget);
    expect(find.text('الأعضاء والعضويات'), findsOneWidget);
  });

  testWidgets('institution and generic roles do not receive academy tools', (tester) async {
    for (final role in ['institution_admin', 'institution_owner', 'admin', 'owner', 'instructor', 'student']) {
      await tester.pumpWidget(MaterialApp(
        home: AcademyToolsPage(academyId: 'academy-a', role: role),
      ));

      expect(find.text('مراجعة طلبات الدفع'), findsNothing, reason: 'role=$role');
      expect(find.text('إسناد المدرّسين إلى الدورات'), findsNothing, reason: 'role=$role');
      expect(find.text('البرامج والدورات والمستويات'), findsNothing, reason: 'role=$role');
      expect(find.text('طلاب الأكاديمية وتقدمهم'), findsNothing, reason: 'role=$role');
      expect(find.text('الأعضاء والعضويات'), findsNothing, reason: 'role=$role');
    }
  });
}
