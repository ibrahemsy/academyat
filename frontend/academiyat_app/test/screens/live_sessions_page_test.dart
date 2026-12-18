import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../lib/screens/catalogue/live_sessions_page.dart';

void main() {
  Widget buildPage({
    required LiveSessionsLoader loader,
    MeetingOpener? opener,
  }) {
    return MaterialApp(
      home: LiveSessionsPage(
        academyId: 'academy-1',
        courseId: 'course-1',
        levelId: 'level-1',
        enrollmentId: 'enrollment-1',
        loadSessions: loader,
        openMeeting: opener,
      ),
    );
  }

  testWidgets('shows an informative empty state and refreshes', (tester) async {
    var calls = 0;
    await tester.pumpWidget(buildPage(loader: () async {
      calls++;
      return [];
    }));
    await tester.pumpAndSettle();

    expect(find.text('لا توجد جلسات مباشرة مجدولة لهذا المستوى حالياً.'), findsOneWidget);
    expect(find.text('ستظهر الجلسات المنشورة هنا عند إضافتها من لوحة المدرّس.'), findsOneWidget);

    await tester.tap(find.text('تحديث'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('shows a retry action after a server failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(buildPage(loader: () async {
      calls++;
      if (calls == 1) throw Exception('تعذر تحميل الجلسات بسبب عطل في الخادم.');
      return [];
    }));
    await tester.pumpAndSettle();

    expect(find.text('تعذر تحميل الجلسات بسبب عطل في الخادم.'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('لا توجد جلسات مباشرة مجدولة لهذا المستوى حالياً.'), findsOneWidget);
  });

  testWidgets('renders a session and opens its HTTPS meeting link', (tester) async {
    String? opened;
    await tester.pumpWidget(buildPage(
      loader: () async => [
        {
          'id': 'session-1',
          'title': {'ar': 'مراجعة الرياضيات', 'en': 'Math review'},
          'startsAt': '2026-12-20T10:00:00Z',
          'meetingUrl': 'https://meet.google.com/abc-defg-hij',
        },
      ],
      opener: (url) async { opened = url; },
    ));
    await tester.pumpAndSettle();

    expect(find.text('مراجعة الرياضيات'), findsOneWidget);
    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    expect(opened, 'https://meet.google.com/abc-defg-hij');
  });

  testWidgets('rejects an insecure meeting URL', (tester) async {
    await tester.pumpWidget(buildPage(
      loader: () async => [
        {'title': 'جلسة غير آمنة', 'meetingUrl': 'http://example.com/meeting'},
      ],
      opener: (_) async => fail('An insecure URL must never be opened.'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    expect(find.text('رابط الاجتماع غير صالح أو غير آمن.'), findsOneWidget);
  });

  testWidgets('rejects meeting URLs containing embedded credentials', (tester) async {
    await tester.pumpWidget(buildPage(
      loader: () async => [
        {
          'title': 'جلسة ببيانات اعتماد',
          'meetingUrl': 'https://student:secret@example.com/meeting',
        },
      ],
      opener: (_) async => fail('A credential-bearing URL must never be opened.'),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('انضمام'));
    await tester.pumpAndSettle();
    expect(find.text('رابط الاجتماع غير صالح أو غير آمن.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
