import 'dart:convert';
import 'dart:io';

import 'package:academiyat_app/api_health_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('ApiHealthService', () {
    test('parses a healthy API and database response', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.example.test/api/v1/health/ready');
        expect(request.headers['Accept'], 'application/json');
        return http.Response(
          jsonEncode({
            'status': 'ready',
            'service': 'academiyat-api',
            'database': 'reachable',
            'version': 'v1',
          }),
          200,
        );
      });
      final service = ApiHealthService(client: client);

      final result = await service.check('https://api.example.test/?token=must-not-leak#private');

      expect(result.isReady, isTrue);
      expect(result.service, 'academiyat-api');
      expect(result.database, 'reachable');
    });

    test('reports database unavailable without treating HTTP 503 as a transport error', () async {
      final client = MockClient((_) async => http.Response(
            jsonEncode({
              'status': 'not_ready',
              'service': 'academiyat-api',
              'database': 'unavailable',
              'version': 'v1',
            }),
            503,
          ));
      final service = ApiHealthService(client: client);

      final result = await service.check('http://localhost:8080');

      expect(result.isReady, isFalse);
      expect(result.httpStatus, 503);
      expect(result.database, 'unavailable');
    });

    test('rejects non-http API origins before making a request', () async {
      var requested = false;
      final client = MockClient((_) async {
        requested = true;
        return http.Response('{}', 200);
      });
      final service = ApiHealthService(client: client);

      await expectLater(
        service.check('file:///tmp/api'),
        throwsA(isA<FormatException>()),
      );
      expect(requested, isFalse);
    });

    test('preserves network transport failures for the diagnostics UI', () async {
      final service = ApiHealthService(
        client: MockClient((_) async => throw const SocketException('offline')),
      );

      await expectLater(
        service.check('http://localhost:8080'),
        throwsA(isA<SocketException>()),
      );
    });

    test('rejects malformed health response JSON', () async {
      final service = ApiHealthService(
        client: MockClient((_) async => http.Response('not-json', 200)),
      );

      await expectLater(
        service.check('http://localhost:8080'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
