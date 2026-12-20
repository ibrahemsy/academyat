import 'package:academiyat_app/screens/admin/course_review_queue_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('course review queue renders bilingual course and review state',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: CourseReviewQueuePage(loadQueue: () async => [
        {
          'id': 'flutter-01',
          'academyId': 'tech',
          'title': {'ar': 'أساسيات Flutter', 'en': 'Flutter basics'},
          'status': 'draft',
          'reviewStatus': 'needs_review',
        },
      ]),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مراجعة الدورات واعتماد النشر'), findsOneWidget);
    expect(find.text('الدورات غير المنشورة أو التي لم تحصل على اعتماد: 1'), findsOneWidget);
    expect(find.text('أساسيات Flutter'), findsOneWidget);
    expect(find.text('الأكاديمية: tech • الدورة: flutter-01'), findsOneWidget);
    expect(find.text('حالة المحتوى: draft • المراجعة: needs_review'), findsOneWidget);
    expect(find.text('اعتماد'), findsOneWidget);
    final rejectAction = find.byKey(const ValueKey('course-review-reject-flutter-01'), skipOffstage: false);
    expect(rejectAction, findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(rejectAction).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening a review dialog locks other review actions until it closes',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: CourseReviewQueuePage(loadQueue: () async => [
        {
          'id': 'flutter-01',
          'academyId': 'tech',
          'title': 'دورة Flutter',
          'status': 'draft',
          'reviewStatus': 'needs_review',
        },
      ]),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('اعتماد').first);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('رفض'), findsOneWidget);
    final lockedRejectAction = find.byKey(
      const ValueKey('course-review-reject-flutter-01'),
      skipOffstage: false,
    );
    expect(lockedRejectAction, findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(lockedRejectAction).onPressed, isNull);
    final refreshButton = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'تحديث',
      skipOffstage: false,
    );
    expect(refreshButton, findsOneWidget);
    expect(tester.widget<IconButton>(refreshButton).onPressed, isNull);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('course-review-reject-flutter-01'), skipOffstage: false)).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty course review queue has a dedicated empty state',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CourseReviewQueuePage(loadQueue: () async => []),
    ));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد دورات بانتظار المراجعة حالياً.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('course review queue retries after temporary failure',
      (tester) async {
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(
      home: CourseReviewQueuePage(loadQueue: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل قائمة المراجعة.');
        return [
          {
            'id': 'recovered',
            'academyId': 'tech',
            'title': 'دورة مستعادة',
            'status': 'draft',
            'reviewStatus': 'in_review',
          },
        ];
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل قائمة المراجعة.'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('دورة مستعادة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
