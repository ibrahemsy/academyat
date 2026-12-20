import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../lib/screens/auth/accept_academy_invitation_page.dart';

ButtonStyleButton _acceptButton(WidgetTester tester) {
  final finder = find.ancestor(
    of: find.text('قبول الدعوة'),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  return tester.widget<ButtonStyleButton>(finder.first);
}

void main() {
  Widget buildPage({AcademyInvitationAcceptor? acceptInvitation}) {
    return MaterialApp(
      home: AcceptAcademyInvitationPage(acceptInvitation: acceptInvitation),
    );
  }

  testWidgets('requires an invitation token', (tester) async {
    await tester.pumpWidget(buildPage(acceptInvitation: (_) async => null));
    await tester.tap(find.text('قبول الدعوة'));
    await tester.pump();

    expect(find.text('أدخل رمز الدعوة.'), findsOneWidget);
  });

  testWidgets('submits a trimmed token and displays success', (tester) async {
    String? submittedToken;
    await tester.pumpWidget(buildPage(acceptInvitation: (token) async {
      submittedToken = token;
      return 'academy-demo';
    }));
    await tester.enterText(find.byType(TextField), '  invitation-token-123  ');
    await tester.tap(find.text('قبول الدعوة'));
    await tester.pumpAndSettle();

    expect(submittedToken, 'invitation-token-123');
    expect(find.text('تم قبول الدعوة والانضمام إلى الأكاديمية بنجاح.'), findsOneWidget);
    expect(find.text('الأكاديمية: academy-demo'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a useful failure and keeps the token for retry', (tester) async {
    await tester.pumpWidget(buildPage(acceptInvitation: (_) async {
      throw Exception('انتهت صلاحية الدعوة. اطلب دعوة جديدة.');
    }));
    await tester.enterText(find.byType(TextField), 'expired-token');
    await tester.tap(find.text('قبول الدعوة'));
    await tester.pumpAndSettle();

    expect(find.text('انتهت صلاحية الدعوة. اطلب دعوة جديدة.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'expired-token');
    expect(_acceptButton(tester).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disables duplicate submission while request is pending', (tester) async {
    var calls = 0;
    final completer = Completer<String?>();
    await tester.pumpWidget(buildPage(acceptInvitation: (_) {
      calls++;
      return completer.future;
    }));
    await tester.enterText(find.byType(TextField), 'valid-token');
    await tester.tap(find.text('قبول الدعوة'));
    await tester.pump();

    expect(calls, 1);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    completer.complete(null);
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.text('تم قبول الدعوة والانضمام إلى الأكاديمية بنجاح.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
