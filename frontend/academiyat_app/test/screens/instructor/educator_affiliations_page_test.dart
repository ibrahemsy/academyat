import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:academiyat_app/screens/instructor/educator_affiliations_page.dart';

http.Response _utf8Response(String body, int statusCode) =>
    http.Response.bytes(utf8.encode(body), statusCode);

void main() {
  testWidgets('loads academy affiliations and submits a teacher request',
      (tester) async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/catalog/academies') {
        return _utf8Response(
          jsonEncode([
            {
              'id': 'academy-north',
              'displayName': {'ar': 'أكاديمية الشمال'},
            },
          ]),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/educator/affiliations') {
        return _utf8Response(
          jsonEncode([
            {
              'academyId': 'academy-north',
              'role': 'teacher',
              'status': 'active',
            },
          ]),
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/educator/affiliations') {
        return _utf8Response('{}', 201);
      }
      return _utf8Response('{"code":"not_found"}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationsPage(
        httpClient: client,
        loadAccessToken: () async => 'test-access-token',
        clearAccessToken: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('أكاديمية الشمال'), findsWidgets);
    expect(find.textContaining('انتساب نشط'), findsOneWidget);
    expect(find.text('مدرّس'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('إرسال طلب الانتساب'));
    await tester.pumpAndSettle();

    final post = requests.singleWhere((request) => request.method == 'POST');
    expect(post.headers['authorization'], 'Bearer test-access-token');
    expect(jsonDecode(post.body), {
      'academyId': 'academy-north',
      'role': 'teacher',
    });
    expect(
      find.text('تم إرسال طلب الانتساب إلى الأكاديمية.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('ignores an older reload that completes after a newer reload',
      (tester) async {
    final academyResponses = <Completer<http.Response>>[];
    final affiliationResponses = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/catalog/academies') {
        final completer = Completer<http.Response>();
        academyResponses.add(completer);
        return completer.future;
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/educator/affiliations') {
        final completer = Completer<http.Response>();
        affiliationResponses.add(completer);
        return completer.future;
      }
      return _utf8Response('[]', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationsPage(
        httpClient: client,
        loadAccessToken: () async => 'test-access-token',
        clearAccessToken: () async {},
      ),
    ));
    await tester.pump();
    expect(academyResponses, hasLength(1));
    expect(affiliationResponses, hasLength(1));

    await tester.tap(find.byTooltip('تحديث'));
    await tester.pump();
    expect(academyResponses, hasLength(2));
    expect(affiliationResponses, hasLength(2));

    academyResponses[1].complete(_utf8Response(
      jsonEncode([
        {'id': 'academy-new', 'displayName': {'ar': 'الأكاديمية الأحدث'}},
      ]),
      200,
    ));
    affiliationResponses[1].complete(_utf8Response('[]', 200));
    await tester.pumpAndSettle();
    expect(find.text('الأكاديمية الأحدث'), findsWidgets);

    academyResponses[0].complete(_utf8Response(
      jsonEncode([
        {'id': 'academy-old', 'displayName': {'ar': 'الأكاديمية القديمة'}},
      ]),
      200,
    ));
    affiliationResponses[0].complete(_utf8Response('[]', 200));
    await tester.pumpAndSettle();

    expect(find.text('الأكاديمية الأحدث'), findsWidgets);
    expect(find.text('الأكاديمية القديمة'), findsNothing);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('does not send duplicate affiliation requests while submitting',
      (tester) async {
    final postResponse = Completer<http.Response>();
    var postCount = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/catalog/academies') {
        return _utf8Response(
          jsonEncode([
            {'id': 'academy-north', 'displayName': {'ar': 'أكاديمية الشمال'}},
          ]),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/v1/educator/affiliations') {
        return _utf8Response('[]', 200);
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/v1/educator/affiliations') {
        postCount++;
        return postResponse.future;
      }
      return _utf8Response('{}', 404);
    });

    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationsPage(
        httpClient: client,
        loadAccessToken: () async => 'test-access-token',
        clearAccessToken: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إرسال طلب الانتساب'));
    await tester.pump();
    expect(postCount, 1);
    expect(find.text('جارٍ إرسال الطلب...'), findsOneWidget);

    await tester.tap(find.text('جارٍ إرسال الطلب...'));
    await tester.pump();
    expect(postCount, 1);

    postResponse.complete(_utf8Response('{}', 201));
    await tester.pumpAndSettle();
    expect(postCount, 1);
    expect(find.text('تم إرسال طلب الانتساب إلى الأكاديمية.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('clears expired session when affiliation API returns 401',
      (tester) async {
    var clearCount = 0;
    final client = MockClient((request) async {
      return _utf8Response('{"code":"unauthorized"}', 401);
    });

    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationsPage(
        httpClient: client,
        loadAccessToken: () async => 'expired-access-token',
        clearAccessToken: () async { clearCount++; },
      ),
    ));
    await tester.pumpAndSettle();

    expect(clearCount, 1);
    expect(find.textContaining('انتهت الجلسة'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });

  testWidgets('shows retry when academy loading fails', (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/v1/catalog/academies') {
        return _utf8Response('{}', 503);
      }
      return _utf8Response('[]', 200);
    });

    await tester.pumpWidget(MaterialApp(
      home: EducatorAffiliationsPage(
        httpClient: client,
        loadAccessToken: () async => 'test-access-token',
        clearAccessToken: () async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('تعذر تحميل قائمة الأكاديميات'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    client.close();
  });
}
