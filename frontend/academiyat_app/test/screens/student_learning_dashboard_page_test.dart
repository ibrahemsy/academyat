import 'package:academiyat_app/screens/student/learning_dashboard_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('student can retry enrollment loading after a server error',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: StudentLearningPage(
        loadEnrollments: () async {
          calls++;
          if (calls == 1) throw Exception('تعذر تحميل دوراتك (HTTP 503)');
          return <Map<String, dynamic>>[];
        },
        loadCertificates: () async => <Map<String, dynamic>>[],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة تحميل الدورات'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsNothing);
    await tester.tap(find.text('إعادة تحميل الدورات'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('لم تسجّل في أي دورة بعد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('student can retry certificate loading independently',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: StudentLearningPage(
        loadEnrollments: () async => <Map<String, dynamic>>[],
        loadCertificates: () async {
          calls++;
          if (calls == 1) throw Exception('تعذر تحميل الشهادات (HTTP 503)');
          return <Map<String, dynamic>>[];
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('إعادة تحميل الشهادات'), findsOneWidget);
    await tester.tap(find.text('إعادة تحميل الشهادات'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('لا توجد شهادات صادرة بعد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('student sees enrollment progress and issued certificate',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: StudentLearningPage(
        loadEnrollments: () async => [
          {
            'enrollmentId': 'enrollment-1',
            'academyId': 'academy-1',
            'courseId': 'course-1',
            'status': 'active',
            'averageProgressPercent': 65,
          },
        ],
        loadCertificates: () async => [
          {
            'certificateNumber': 'CERT-2026-001',
            'academyId': 'academy-1',
            'courseId': 'course-1',
            'status': 'issued',
            'issuedAt': '2026-12-10T09:00:00Z',
            'lessonCount': 12,
          },
        ],
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('دوراتي'), findsOneWidget);
    expect(find.text('course-1'), findsNWidgets(2));
    expect(find.textContaining('التقدم: 65%'), findsOneWidget);
    expect(find.textContaining('نشط'), findsOneWidget);
    expect(find.text('شهاداتي'), findsOneWidget);
    expect(find.textContaining('CERT-2026-001'), findsOneWidget);
    expect(find.textContaining('صادرة وصالحة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
