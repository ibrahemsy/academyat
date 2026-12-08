import 'dart:convert';
import 'dart:io';

import 'package:academiyat_app/api_diagnostics_page.dart';
import 'package:academiyat_app/api_health_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('shows API and database ready state', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: ApiHealthService(
          client: MockClient((_) async => http.Response(
                jsonEncode({
                  'status': 'ready',
                  'service': 'academiyat-api',
                  'database': 'reachable',
                  'version': 'v1',
                }),
                200,
              )),
        ),
      ),
    ));

    await tester.pumpAndSettle();

    expect(find.text('الخادم وقاعدة البيانات يعملان'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is SelectableText && widget.data!.contains('قاعدة البيانات: reachable')),
        findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is SelectableText && widget.data == 'http://localhost:8080'),
        findsOneWidget);
  });

  testWidgets('shows database unavailable state from HTTP 503', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: ApiHealthService(
          client: MockClient((_) async => http.Response(
                jsonEncode({
                  'status': 'not_ready',
                  'service': 'academiyat-api',
                  'database': 'unavailable',
                  'version': 'v1',
                }),
                503,
              )),
        ),
      ),
    ));

    await tester.pumpAndSettle();

    expect(find.text('الخادم غير جاهز'), findsOneWidget);
    expect(find.byWidgetPredicate((widget) =>
        widget is SelectableText && widget.data!.contains('HTTP 503')),
        findsOneWidget);
  });

  testWidgets('shows a clear message when the API cannot be reached', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: ApiHealthService(
          client: MockClient((_) async => throw const SocketException('offline')),
        ),
      ),
    ));

    await tester.pumpAndSettle();

    expect(find.text('تعذر الوصول إلى الخادم'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is SelectableText &&
            widget.data!.contains('تعذر الاتصال بالشبكة') &&
            widget.data!.contains('تحقق من عنوان الخادم'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('refresh button repeats the readiness request', (tester) async {
    var requests = 0;
    final service = ApiHealthService(
      client: MockClient((_) async {
        requests++;
        return http.Response(
          jsonEncode({
            'status': 'ready',
            'service': 'academiyat-api',
            'database': 'reachable',
            'version': 'v1',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: service,
      ),
    ));
    await tester.pumpAndSettle();

    expect(requests, 1);
    await tester.tap(find.byTooltip('إعادة الفحص'));
    await tester.pumpAndSettle();

    expect(requests, 2);
  });

  testWidgets('rechecks readiness when the API address changes', (tester) async {
    final requestedUrls = <String>[];
    final service = ApiHealthService(
      client: MockClient((request) async {
        requestedUrls.add(request.url.toString());
        return http.Response(
          jsonEncode({
            'status': 'ready',
            'service': 'academiyat-api',
            'database': 'reachable',
            'version': 'v1',
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: service,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'https://api.example.test/platform',
        healthService: service,
      ),
    ));
    await tester.pumpAndSettle();

    expect(requestedUrls, [
      'http://localhost:8080/api/v1/health/ready',
      'https://api.example.test/platform/api/v1/health/ready',
    ]);
    expect(find.text('https://api.example.test/platform'), findsOneWidget);
  });

  testWidgets('does not dispose an injected health service', (tester) async {
    final service = _TrackingApiHealthService();

    await tester.pumpWidget(MaterialApp(
      home: ApiDiagnosticsPage(
        apiBaseUrl: 'http://localhost:8080',
        healthService: service,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));

    expect(service.wasDisposed, isFalse);
  });
}

class _TrackingApiHealthService extends ApiHealthService {
  _TrackingApiHealthService()
      : super(
          client: MockClient((_) async => http.Response(
                jsonEncode({
                  'status': 'ready',
                  'service': 'academiyat-api',
                  'database': 'reachable',
                  'version': 'v1',
                }),
                200,
              )),
        );

  bool wasDisposed = false;

  @override
  void dispose() {
    wasDisposed = true;
    super.dispose();
  }
}
