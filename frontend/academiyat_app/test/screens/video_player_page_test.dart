import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/screens/catalogue/video_player_page.dart';

void main() {
  testWidgets('shows a validation message for an empty stream URL',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: VideoPlayerPage(title: 'درس تجريبي', streamUrl: ''),
    ));
    await tester.pumpAndSettle();

    expect(
      find.text('تعذر تشغيل الفيديو\nرابط الفيديو غير صالح.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects HTTP URLs that do not include a host', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: VideoPlayerPage(
        title: 'درس تجريبي',
        streamUrl: 'https:///missing-host',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('رابط الفيديو غير صالح.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects non-HTTP video URLs without initializing the player',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: VideoPlayerPage(
        title: 'درس تجريبي',
        streamUrl: 'javascript:alert(1)',
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('رابط الفيديو غير صالح.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
