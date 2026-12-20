import 'package:academiyat_app/models/academy.dart';
import 'package:academiyat_app/models/catalogue.dart';
import 'package:academiyat_app/screens/admin/reports_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Catalogue sampleCatalogue() => const Catalogue(
      academies: [
        Academy(
          id: 'technology',
          title: {'ar': 'أكاديمية التقنية', 'en': 'Technology Academy'},
          stage: 'professional',
        ),
        Academy(
          id: 'business',
          title: {'ar': 'أكاديمية الأعمال', 'en': 'Business Academy'},
          stage: 'professional',
        ),
      ],
      courses: [
        {
          'id': 'python',
          'title': {'ar': 'أساسيات بايثون', 'en': 'Python Fundamentals'},
          'academyId': 'technology',
          'stage': 'professional',
        },
        {
          'id': 'accounting',
          'title': {'ar': 'المحاسبة المالية', 'en': 'Financial Accounting'},
          'academyId': 'business',
          'stage': 'basic',
        },
      ],
    );

void main() {
  testWidgets('reports show academy/course metrics, stages and searchable courses', (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(
      home: AdminReportsPage(loadCatalogue: () async => sampleCatalogue()),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('أكاديمية التقنية'), findsOneWidget);
    expect(find.text('الأكاديميات المنشورة'), findsOneWidget);
    expect(find.text('الدورات المنشورة'), findsNWidgets(2));
    expect(find.text('التعليم المهني'), findsNWidgets(2));
    expect(find.text('التعليم الأساسي'), findsNWidgets(2));
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(find.text('المحاسبة المالية'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('reports-course-search')), 'محاسبة');
    await tester.pumpAndSettle();
    expect(find.text('المحاسبة المالية'), findsOneWidget);
    expect(find.text('أساسيات بايثون'), findsNothing);
    expect(find.text('النتائج: 1 من 2'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('reports-course-search')), 'Python Fundamentals');
    await tester.pumpAndSettle();
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(find.text('المحاسبة المالية'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('reports-course-search')), 'Technology Academy');
    await tester.pumpAndSettle();
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(find.text('المحاسبة المالية'), findsNothing);
    expect(find.text('النتائج: 1 من 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('empty catalogue has a useful zero-content report state', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: AdminReportsPage(
        loadCatalogue: _emptyCatalogue,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد بيانات دورات لعرض التوزيع.'), findsOneWidget);
    expect(find.text('النتائج: 0 من 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('report errors can be retried without leaving the report screen', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: AdminReportsPage(loadCatalogue: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل التقارير (HTTP 503).');
        return sampleCatalogue();
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل التقارير (HTTP 503).'), findsOneWidget);
    await tester.tap(find.text('إعادة تحميل التقارير'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<Catalogue> _emptyCatalogue() async => const Catalogue(
      academies: [],
      courses: [],
    );
