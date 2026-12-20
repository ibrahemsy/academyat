import 'package:academiyat_app/screens/creator/creator_workspace_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _openCreator(
  WidgetTester tester, {
  required CreatorWorkspaceLoader loadWorkspace,
  required CreatorChannelsLoader loadChannels,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: CreatorWorkspacePage(
      loadWorkspace: loadWorkspace,
      loadChannels: loadChannels,
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows creator workspace and linked YouTube channels',
      (tester) async {
    await _openCreator(
      tester,
      loadWorkspace: () async => {
        'publicSlug': 'my-academy',
        'status': 'approved',
      },
      loadChannels: () async => [
        {
          'channelTitle': 'قناة البرمجة',
          'provider': 'YouTube',
          'verificationStatus': 'verified',
          'channelUrl': 'https://www.youtube.com/@coding',
        },
      ],
    );

    expect(find.text('الصفحة: my-academy'), findsOneWidget);
    expect(find.text('الحالة: مفعّلة'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('قناة البرمجة'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('قناة البرمجة'), findsOneWidget);
    expect(find.textContaining('تم التحقق من القناة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offers workspace creation when creator has no workspace',
      (tester) async {
    var channelLoads = 0;
    await _openCreator(
      tester,
      loadWorkspace: () async => null,
      loadChannels: () async {
        channelLoads++;
        return <Map<String, dynamic>>[];
      },
    );

    expect(find.text('ليس لديك مساحة منشئ بعد. أنشئ واحدة للبدء.'), findsOneWidget);
    expect(find.text('إنشاء مساحة المنشئ'), findsOneWidget);
    expect(channelLoads, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('displays load failure and retries successfully',
      (tester) async {
    var attempts = 0;
    await _openCreator(
      tester,
      loadWorkspace: () async {
        attempts++;
        if (attempts == 1) throw Exception('تعذر تحميل مساحة المنشئ مؤقتاً.');
        return {
          'publicSlug': 'retry-workspace',
          'status': 'pending_review',
        };
      },
      loadChannels: () async => <Map<String, dynamic>>[],
    );

    expect(find.text('تعذر تحميل مساحة المنشئ مؤقتاً.'), findsOneWidget);
    await tester.tap(find.byTooltip('تحديث'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('الصفحة: retry-workspace'), findsOneWidget);
    expect(find.text('تعذر تحميل مساحة المنشئ مؤقتاً.'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
