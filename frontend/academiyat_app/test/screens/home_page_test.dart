import 'dart:async';

import 'package:academiyat_app/models/academy.dart';
import 'package:academiyat_app/models/catalogue.dart';
import 'package:academiyat_app/screens/catalogue/home_page.dart';
import 'package:academiyat_app/services/guest_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Catalogue _catalogue() => const Catalogue(
  academies: [
    Academy(id: 'tech', title: {'ar': 'أكاديمية التقنية'}, stage: 'professional'),
    Academy(id: 'school', title: {'ar': 'الأكاديمية المدرسية'}, stage: 'basic'),
  ],
  courses: [
    {
      'id': 'flutter-basics',
      'academyId': 'tech',
      'stage': 'professional',
      'departmentId': 'information_technology_engineering',
      'title': {'ar': 'أساسيات Flutter'},
      'description': {'ar': 'تعلم بناء التطبيقات'},
      'pricing': {'isFree': true, 'amountMinor': 0},
    },
    {
      'id': 'math-grade-7',
      'academyId': 'school',
      'stage': 'basic',
      'departmentId': 'education_training',
      'title': {'ar': 'رياضيات الصف السابع'},
      'description': {'ar': 'منهج الرياضيات'},
    },
  ],
);

void main() {
  tearDown(GuestMode.leave);

  testWidgets('role workspaces render before optional creator lookup completes',
      (tester) async {
    final creatorLookup = Completer<bool>();
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        loadCatalogue: () async => _catalogue(),
        loadCurrentUser: () async => {'role': 'student'},
        loadCreatorWorkspace: () => creatorLookup.future,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لوحة التعلم'), findsOneWidget);
    expect(find.text('طلباتي / المدفوعات'), findsOneWidget);
    expect(find.text('الأرباح والعمولات والتسويات'), findsNothing);

    creatorLookup.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('لوحة التعلم'), findsOneWidget);
    expect(find.text('الأرباح والعمولات والتسويات'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('home displays academies and course cards from the catalogue',
      (tester) async {
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        loadCatalogue: () async => _catalogue(),
        enableAccountCapabilityLookup: false,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('MY ACADEMY'), findsOneWidget);
    expect(find.text('الأكاديميات (2)'), findsOneWidget);
    expect(find.text('أكاديمية التقنية'), findsOneWidget);
    expect(find.text('أساسيات Flutter'), findsOneWidget);
    expect(find.text('رياضيات الصف السابع'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('search filters the course list and clear restores results',
      (tester) async {
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        loadCatalogue: () async => _catalogue(),
        enableAccountCapabilityLookup: false,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'رياضيات');
    await tester.pumpAndSettle();
    expect(find.text('رياضيات الصف السابع'), findsOneWidget);
    expect(find.text('أساسيات Flutter'), findsNothing);
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    expect(find.text('أساسيات Flutter'), findsOneWidget);
    expect(find.text('رياضيات الصف السابع'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('guest mode shows a clear visitor banner and login entry',
      (tester) async {
    GuestMode.enter();
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(loadCatalogue: () async => _catalogue()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أنت تتصفح أكاديميات كزائر'), findsOneWidget);
    expect(find.text('تسجيل الدخول أو إنشاء حساب'), findsWidgets);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('drawer sign-in refreshes server-authoritative role navigation',
      (tester) async {
    GuestMode.enter();
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        loadCatalogue: () async => _catalogue(),
        loadCurrentUser: () async => {'role': 'student', 'memberships': []},
        loadCreatorWorkspace: () async => false,
        authPageBuilder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () {
                GuestMode.leave();
                Navigator.of(context).pop(true);
              },
              child: const Text('Complete sign in'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لوحة التعلم'), findsNothing);
    await tester.tap(find.text('تسجيل الدخول أو إنشاء حساب').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete sign in'));
    await tester.pumpAndSettle();

    expect(find.text('لوحة التعلم'), findsOneWidget);
    expect(find.text('طلباتي / المدفوعات'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('catalogue load failure offers retry and recovers',
      (tester) async {
    var attempts = 0;
    await tester.view.setPhysicalSize(const Size(1280, 900));
    await tester.view.setDevicePixelRatio(1);
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        enableAccountCapabilityLookup: false,
        loadCatalogue: () async {
        attempts++;
        if (attempts == 1) throw Exception('فشل مؤقت في تحميل الفهرس.');
        return _catalogue();
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('فشل مؤقت في تحميل الفهرس.'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('أساسيات Flutter'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
