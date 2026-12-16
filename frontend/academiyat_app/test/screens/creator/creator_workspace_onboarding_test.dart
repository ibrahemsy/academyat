import 'package:academiyat_app/screens/creator/creator_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('user without a creator workspace sees onboarding form', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CreatorWorkspacePage(
        loadWorkspace: () async => null,
        loadChannels: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ليس لديك مساحة منشئ بعد. أنشئ واحدة للبدء.'), findsOneWidget);
    expect(find.text('اسم الصفحة (slug)'), findsOneWidget);
    expect(find.text('إنشاء مساحة المنشئ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
