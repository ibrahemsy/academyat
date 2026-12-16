import 'package:academiyat_app/screens/admin/institution_directory_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('SuperAdmin can recover institution ownership with a reason',
      (tester) async {
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    String? recoveredInstitution;
    String? recoveredOwner;
    String? recoveryReason;
    await tester.pumpWidget(MaterialApp(
      home: InstitutionDirectoryPage(
        loadInstitutions: () async => [
          {
            'institutionId': '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4',
            'slug': 'north-group',
            'legalName': 'North Academy Group Ltd',
            'displayName': {'ar': 'مجموعة أكاديميات الشمال'},
            'countryCode': 'GB',
            'status': 'active',
          },
        ],
        loadRecoveryCandidates: (institutionId) async => [
          {
            'userId': 'c30b87f8-15e9-4f9a-a3de-6d43f3e5c77e',
            'email': 'admin@example.invalid',
            'role': 'institution_admin',
          },
        ],
        recoverOwnership: (institutionId, ownerId, reason) async {
          recoveredInstitution = institutionId;
          recoveredOwner = ownerId;
          recoveryReason = reason;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('استعادة الملكية'));
    await tester.pumpAndSettle();
    expect(find.text('استعادة ملكية المؤسسة'), findsOneWidget);
    expect(find.textContaining('admin@example.invalid'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'Verified by platform support after documented owner access loss.',
    );
    await tester.tap(find.text('تأكيد استعادة الملكية'));
    await tester.pumpAndSettle();

    expect(recoveredInstitution, '7b5e37f0-83e7-4d73-9b72-5f7e9dbb38e4');
    expect(recoveredOwner, 'c30b87f8-15e9-4f9a-a3de-6d43f3e5c77e');
    expect(
      recoveryReason,
      'Verified by platform support after documented owner access loss.',
    );
    expect(
      find.text('تمت استعادة ملكية المؤسسة وتسجيل العملية في سجل التدقيق.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
