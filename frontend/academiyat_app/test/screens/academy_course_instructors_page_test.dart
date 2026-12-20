import 'package:academiyat_app/screens/admin/academy_course_instructors_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget page(Future<List<Map<String, dynamic>>> Function() load) =>
      MaterialApp(home: AcademyCourseInstructorsPage(
        academyId: 'academy-demo',
        loadCourses: load,
      ));

  testWidgets('renders localized academy courses for instructor assignment', (tester) async {
    await tester.pumpWidget(page(() async => [
      {'id': 'python-basics', 'title': {'ar': 'أساسيات بايثون', 'en': 'Python Basics'}},
      {'id': 'accounting', 'title': 'المحاسبة'},
    ]));
    await tester.pumpAndSettle();
    expect(find.text('أساسيات بايثون'), findsOneWidget);
    expect(find.text('python-basics'), findsOneWidget);
    expect(find.text('المحاسبة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a useful empty state when academy has no courses', (tester) async {
    await tester.pumpWidget(page(() async => []));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا توجد دورات في فهرس هذه الأكاديمية'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('exposes retry after a temporary course catalogue failure', (tester) async {
    var calls = 0;
    await tester.pumpWidget(page(() async {
      calls++;
      if (calls == 1) throw Exception('تعذر تحميل دورات الأكاديمية (HTTP 503).');
      return [{'id': 'networking', 'title': {'ar': 'الشبكات'}}];
    }));
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('الشبكات'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
