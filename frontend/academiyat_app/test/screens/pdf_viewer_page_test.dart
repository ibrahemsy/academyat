import 'package:academiyat_app/screens/catalogue/pdf_viewer_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens the requested PDF externally and keeps a manual open action', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: PdfViewerPage(
      title: 'دليل الطالب',
      pdfUrl: 'https://cdn.example.test/student-guide.pdf',
      openPdf: (uri) async { opened.add(uri); return true; },
    )));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('دليل الطالب'), findsNWidgets(2));
    expect(opened, [Uri.parse('https://cdn.example.test/student-guide.pdf')]);
    await tester.tap(find.text('فتح ملف PDF'));
    await tester.pumpAndSettle();
    expect(opened, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a clear error when the external PDF viewer cannot open the file', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PdfViewerPage(
      title: 'ملف المنهج',
      pdfUrl: 'https://cdn.example.test/curriculum.pdf',
      openPdf: (_) async => false,
    )));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('تعذر فتح ملف PDF في عارض خارجي.'), findsOneWidget);
    expect(find.text('فتح ملف PDF'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an actionable message when opening the PDF throws', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PdfViewerPage(
      title: 'ملحق الدورة',
      pdfUrl: 'https://cdn.example.test/appendix.pdf',
      openPdf: (_) async => throw Exception('platform unavailable'),
    )));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.textContaining('تعذر فتح الملف'), findsOneWidget);
    expect(find.textContaining('platform unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects non-HTTPS PDF URLs without invoking the external opener',
      (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: PdfViewerPage(
      title: 'ملف غير آمن',
      pdfUrl: 'http://cdn.example.test/document.pdf',
      openPdf: (uri) async { opened.add(uri); return true; },
    )));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.text('رابط ملف PDF غير صالح أو غير آمن.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects malformed PDF URLs without throwing', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: PdfViewerPage(
      title: 'ملف تالف',
      pdfUrl: 'https:///missing-host.pdf',
      openPdf: (uri) async { opened.add(uri); return true; },
    )));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(opened, isEmpty);
    expect(find.text('رابط ملف PDF غير صالح أو غير آمن.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
