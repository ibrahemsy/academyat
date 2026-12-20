import 'package:academiyat_app/models/catalogue.dart';
import 'package:academiyat_app/screens/catalogue/home_page.dart';
import 'package:academiyat_app/services/guest_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(GuestMode.leave);

  Future<void> pumpHome(WidgetTester tester) async {
    GuestMode.enter();
    await tester.pumpWidget(MaterialApp(
      home: AcademiyatHomePage(
        loadCatalogue: () async => const Catalogue(
          academies: [],
          courses: [],
        ),
        enableAccountCapabilityLookup: false,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('home catalogue renders its new welcome layout on mobile', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);

    expect(find.text('مساحة تعلّمك تبدأ من هنا'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('الأكاديميات (0)'),
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('الأكاديميات (0)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('الدورات المتاحة: 0'),
      220,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('الدورات المتاحة: 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home welcome action navigates to professional courses', (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpHome(tester);

    await tester.tap(find.text('اكتشف الدورات'));
    await tester.pumpAndSettle();

    final professionalNavigationItem = find.ancestor(
      of: find.text('الدورات المهنية').first,
      matching: find.byType(ListTile),
    );
    expect(
      tester.widget<ListTile>(professionalNavigationItem).selected,
      isTrue,
    );
    expect(find.text('الدورات المهنية'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
