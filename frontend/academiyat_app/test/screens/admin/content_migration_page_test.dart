import 'package:academiyat_app/screens/admin/content_migration_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('content migration UI requires a dry run and explicit apply confirmation',
      (tester) async {
    var previewCalls = 0;
    final applyCalls = <bool>[];

    Future<Map<String, dynamic>> loadPreview() async {
      previewCalls++;
      return {
        'academyId': 'technology',
        'filesScanned': 2,
        'databaseDocumentsScanned': 0,
        'itemCount': 2,
        'returnedItemCount': 2,
        'truncated': false,
        'counts': {'missing_in_database': 2},
        'items': <Map<String, dynamic>>[],
      };
    }

    Future<Map<String, dynamic>> runBackfill({required bool apply}) async {
      applyCalls.add(apply);
      if (!apply) {
        return {
          'academyId': 'technology',
          'applied': false,
          'coursesScanned': 1,
          'insertedCourses': 0,
          'insertedLevels': 0,
          'alreadyPresentDocuments': 0,
          'skippedCourses': 0,
          'courses': [
            {
              'courseId': 'course-a',
              'status': 'would_insert',
              'candidateDocuments': 2,
              'insertedDocuments': 0,
              'alreadyPresentDocuments': 0,
              'detail': 'dry run only',
            },
          ],
        };
      }
      return {
        'academyId': 'technology',
        'applied': true,
        'coursesScanned': 1,
        'insertedCourses': 1,
        'insertedLevels': 1,
        'alreadyPresentDocuments': 0,
        'skippedCourses': 0,
        'courses': [
          {
            'courseId': 'course-a',
            'status': 'inserted',
            'candidateDocuments': 2,
            'insertedDocuments': 2,
            'alreadyPresentDocuments': 0,
            'detail': 'inserted',
          },
        ],
      };
    }

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: ContentMigrationPage(
        academyId: 'technology',
        loadPreview: loadPreview,
        runBackfill: runBackfill,
      ),
    ));
    await tester.pumpAndSettle();

    expect(previewCalls, 1);
    expect(find.text('ملفات JSON المفحوصة'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('تشغيل التجربة الجافة'), findsOneWidget);
    expect(find.text('تأكيد ترحيل المستندات الناقصة'), findsNothing);

    await tester.ensureVisible(find.text('تشغيل التجربة الجافة'));
    await tester.tap(find.text('تشغيل التجربة الجافة'));
    await tester.pumpAndSettle();

    expect(applyCalls, [false]);
    expect(find.text('مستندات مرشحة للإضافة'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    expect(find.text('تأكيد ترحيل المستندات الناقصة'), findsOneWidget);

    await tester.ensureVisible(find.text('تأكيد ترحيل المستندات الناقصة'));
    await tester.tap(find.text('تأكيد ترحيل المستندات الناقصة'));
    await tester.pumpAndSettle();

    expect(find.text('تنفيذ الترحيل'), findsOneWidget);
    expect(find.textContaining('لن تُستبدل المستندات الموجودة.'), findsOneWidget);

    await tester.tap(find.text('تنفيذ الترحيل'));
    await tester.pumpAndSettle();

    expect(applyCalls, [false, true]);
    expect(previewCalls, 2);
    expect(find.text('نتيجة الترحيل الفعلي'), findsOneWidget);
    expect(find.text('دورات أُضيفت'), findsOneWidget);
    expect(find.text('مستويات أُضيفت'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('migration apply button stays disabled when dry run finds no candidates',
      (tester) async {
    Future<Map<String, dynamic>> loadPreview() async => {
          'academyId': 'technology',
          'filesScanned': 1,
          'databaseDocumentsScanned': 1,
          'itemCount': 1,
          'returnedItemCount': 1,
          'truncated': false,
          'counts': {'identical': 1},
          'items': <Map<String, dynamic>>[],
        };

    Future<Map<String, dynamic>> runBackfill({required bool apply}) async => {
          'academyId': 'technology',
          'applied': false,
          'coursesScanned': 1,
          'insertedCourses': 0,
          'insertedLevels': 0,
          'alreadyPresentDocuments': 1,
          'skippedCourses': 0,
          'courses': [
            {
              'courseId': 'course-a',
              'status': 'already_current',
              'candidateDocuments': 0,
              'insertedDocuments': 0,
              'alreadyPresentDocuments': 1,
              'detail': 'already current',
            },
          ],
        };

    tester.view.physicalSize = const Size(1000, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: ContentMigrationPage(
        academyId: 'technology',
        loadPreview: loadPreview,
        runBackfill: runBackfill,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('تشغيل التجربة الجافة'));
    await tester.tap(find.text('تشغيل التجربة الجافة'));
    await tester.pumpAndSettle();

    expect(find.text('تأكيد ترحيل المستندات الناقصة'), findsOneWidget);
    await tester.ensureVisible(find.text('تأكيد ترحيل المستندات الناقصة'));
    await tester.tap(find.text('تأكيد ترحيل المستندات الناقصة'));
    await tester.pumpAndSettle();

    expect(find.text('تنفيذ الترحيل'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
