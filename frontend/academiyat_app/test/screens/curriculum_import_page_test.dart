import 'package:academiyat_app/screens/admin/curriculum_import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the ZIP preview workflow and explains that it does not publish',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CurriculumImportPage(academyId: 'academy-1'),
      ),
    );

    expect(find.text('معاينة حزمة المنهج'), findsOneWidget);
    expect(find.text('اختيار ملف ZIP وفحصه'), findsOneWidget);
    expect(find.text('الحد الأقصى للحزمة: 128 MB'), findsOneWidget);
    expect(
      find.textContaining('سيُفحص المحتوى دون حفظه أو نشره'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
