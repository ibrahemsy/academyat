import 'package:academiyat_app/screens/auth/profile_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('profile renders identity, role and academy memberships', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(loadProfile: () async => {
        'displayName': 'مستخدم تجريبي',
        'email': 'demo@example.com',
        'role': 'student',
        'memberships': [
          {'academyId': 'technology', 'role': 'student', 'status': 'active'},
        ],
        'institutions': [
          {
            'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
            'legalName': 'North Academy Group Ltd',
            'displayName': {'ar': 'مجموعة أكاديميات الشمال'},
            'role': 'institution_owner',
            'institutionStatus': 'active',
          },
        ],
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مستخدم تجريبي'), findsOneWidget);
    expect(find.text('demo@example.com'), findsOneWidget);
    expect(find.text('student'), findsOneWidget);
    expect(find.text('technology'), findsOneWidget);
    expect(find.text('student • active'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('عضويات المؤسسات'), 180);
    expect(find.text('عضويات المؤسسات'), findsOneWidget);
    expect(find.text('مجموعة أكاديميات الشمال'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('فتح مساحة إدارة المؤسسات'), 180);
    expect(find.text('فتح مساحة إدارة المؤسسات'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('تغيير كلمة المرور'), 180);
    expect(find.text('تغيير كلمة المرور'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-out profile offers a login path', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(loadProfile: () async => null),
    ));
    await tester.pumpAndSettle();

    expect(find.text('غير مسجّل الدخول.'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('profile server errors can be retried', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(loadProfile: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل الملف الشخصي (HTTP 503)');
        return {'email': 'recovered@example.com', 'memberships': []};
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل الملف الشخصي (HTTP 503)'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('recovered@example.com'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('authentication errors offer login and retry', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(
        loadProfile: () async => Future<Map<String, dynamic>?>.error(
          Exception('انتهت الجلسة. سجّل الدخول مجدداً.'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
