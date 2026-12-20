import 'dart:async';

import 'package:academiyat_app/screens/admin/course_instructors_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('course instructor assignment validates email and refreshes the list', (tester) async {
    final assigned = <String>[];
    var records = <Map<String, dynamic>>[
      {'email': 'teacher.one@example.com', 'assignedAt': '2026-12-15'},
    ];

    await tester.pumpWidget(MaterialApp(
      home: CourseInstructorsPage(
        academyId: 'academy-1',
        courseId: 'course-1',
        courseTitle: 'أساسيات البرمجة',
        loadInstructors: () async => List<Map<String, dynamic>>.of(records),
        assignInstructor: (email) async {
          assigned.add(email);
          records = [
            ...records,
            {'email': email, 'assignedAt': '2026-12-15'},
          ];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أساسيات البرمجة'), findsOneWidget);
    expect(find.text('teacher.one@example.com'), findsOneWidget);

    await tester.tap(find.text('إسناد المدرّس'));
    await tester.pumpAndSettle();
    expect(find.text('أدخل بريداً إلكترونياً صحيحاً.'), findsOneWidget);
    expect(assigned, isEmpty);

    await tester.enterText(find.byType(TextField), 'teacher.two@example.com');
    await tester.tap(find.text('إسناد المدرّس'));
    await tester.pumpAndSettle();

    expect(assigned, ['teacher.two@example.com']);
    expect(find.text('teacher.two@example.com'), findsOneWidget);
    expect(find.text('تم إسناد المدرّس إلى الدورة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('prevents duplicate instructor assignment while a request is pending',
      (tester) async {
    final pending = Completer<void>();
    var assignmentCalls = 0;
    await tester.pumpWidget(MaterialApp(
      home: CourseInstructorsPage(
        academyId: 'academy-1',
        courseId: 'course-1',
        courseTitle: 'دورة تجريبية',
        loadInstructors: () async => <Map<String, dynamic>>[],
        assignInstructor: (email) {
          expect(email, 'teacher@example.com');
          assignmentCalls++;
          return pending.future;
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'teacher@example.com');
    await tester.tap(find.text('إسناد المدرّس'));
    await tester.pump();
    expect(assignmentCalls, 1);

    await tester.tap(find.text('إسناد المدرّس'));
    await tester.pump();
    expect(assignmentCalls, 1);

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('تم إسناد المدرّس إلى الدورة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('course instructor removal requires confirmation and refreshes the list', (tester) async {
    var removed = '';
    var records = <Map<String, dynamic>>[
      {'email': 'teacher@example.com', 'assignedAt': '2026-12-15'},
    ];
    await tester.pumpWidget(MaterialApp(
      home: CourseInstructorsPage(
        academyId: 'academy-1',
        courseId: 'course-1',
        courseTitle: 'دورة تجريبية',
        loadInstructors: () async => List<Map<String, dynamic>>.of(records),
        removeInstructor: (email) async {
          removed = email;
          records = records.where((item) => item['email'] != email).toList();
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('إلغاء الإسناد'));
    await tester.pumpAndSettle();
    expect(find.text('هل تريد إزالة teacher@example.com من هذه الدورة؟ لن تُحذف عضويته من الأكاديمية.'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);

    await tester.tap(find.byTooltip('إلغاء الإسناد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إزالة'));
    await tester.pumpAndSettle();
    expect(removed, 'teacher@example.com');
    expect(find.text('لم يتم إسناد مدرّسين إلى هذه الدورة بعد.'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'teacher@example.com'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
