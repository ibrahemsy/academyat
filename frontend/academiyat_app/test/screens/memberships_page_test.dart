import 'package:academiyat_app/screens/admin/memberships_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows empty states for memberships and invitations',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AcademyMembershipsPage(
        academyId: 'academy-demo',
        loadMembers: () async => <Map<String, dynamic>>[],
        loadInvitations: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أعضاء academy-demo'), findsOneWidget);
    expect(find.text('لا توجد دعوات مسجلة.'), findsOneWidget);
    expect(find.text('إدارة الأعضاء (0 من 0)'), findsOneWidget);
    expect(find.text('لا توجد عضويات تطابق البحث والتصفية.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders invitation and member records with their role and status',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AcademyMembershipsPage(
        academyId: 'academy-demo',
        loadMembers: () async => [
          {
            'email': 'learner@example.com',
            'userId': 'user-101',
            'role': 'student',
            'status': 'active',
          },
          {
            'email': 'teacher@example.com',
            'userId': 'user-202',
            'role': 'instructor',
            'status': 'suspended',
          },
        ],
        loadInvitations: () async => [
          {
            'email': 'invited@example.com',
            'role': 'student',
            'status': 'pending',
            'expiresAt': '2026-12-22T00:00:00Z',
          },
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('invited@example.com'), findsOneWidget);
    expect(find.textContaining('student • pending'), findsOneWidget);
    expect(find.text('learner@example.com'), findsOneWidget);
    expect(find.text('teacher@example.com'), findsOneWidget);
    expect(find.text('إدارة الأعضاء (2 من 2)'), findsOneWidget);
    expect(find.byTooltip('إصدار رمز جديد'), findsOneWidget);
    expect(find.byTooltip('إلغاء الدعوة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters the displayed membership list by search text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AcademyMembershipsPage(
        academyId: 'academy-demo',
        loadMembers: () async => [
          {
            'email': 'first@example.com',
            'userId': 'user-1',
            'role': 'student',
            'status': 'active',
          },
          {
            'email': 'second@example.com',
            'userId': 'user-2',
            'role': 'instructor',
            'status': 'active',
          },
        ],
        loadInvitations: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == 'بحث بالبريد أو معرّف الحساب'),
      'second@',
    );
    await tester.pumpAndSettle();

    expect(find.text('إدارة الأعضاء (1 من 2)'), findsOneWidget);
    expect(find.text('second@example.com'), findsOneWidget);
    expect(find.text('first@example.com'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invitation refresh reloads invitations without reloading members',
      (tester) async {
    var memberLoads = 0;
    var invitationLoads = 0;
    await tester.pumpWidget(MaterialApp(
      home: AcademyMembershipsPage(
        academyId: 'academy-demo',
        loadMembers: () async {
          memberLoads++;
          return <Map<String, dynamic>>[];
        },
        loadInvitations: () async {
          invitationLoads++;
          return <Map<String, dynamic>>[];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(memberLoads, 1);
    expect(invitationLoads, 1);
    await tester.tap(find.byTooltip('تحديث الدعوات'));
    await tester.pumpAndSettle();

    expect(memberLoads, 1);
    expect(invitationLoads, 2);
    expect(tester.takeException(), isNull);
  });

}
