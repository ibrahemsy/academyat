import 'dart:convert';

import 'package:academiyat_app/creator_marketplace_catalog_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('CreatorMarketplaceCatalogService', () {
    test('requests the public catalogue endpoint and parses course items', () async {
      final client = MockClient((request) async {
        expect(
          request.url.toString(),
          'https://api.example.test/api/v1/creator/catalog/courses',
        );
        expect(request.headers['Accept'], 'application/json');
        return http.Response(
          jsonEncode([
            {
              'id': 'course-1',
              'publicSlug': 'teacher-one',
              'title': 'Flutter',
            },
          ]),
          200,
        );
      });
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'https://api.example.test?private=discarded#fragment',
        client: client,
      );

      final courses = await service.load();

      expect(courses, hasLength(1));
      expect(courses.single['id'], 'course-1');
      expect(courses.single['title'], 'Flutter');
    });

    test('preserves a configured API path prefix', () async {
      final client = MockClient((request) async {
        expect(
          request.url.path,
          '/academy/api/v1/creator/catalog/courses',
        );
        return http.Response('[]', 200);
      });
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'https://api.example.test/academy/',
        client: client,
      );

      expect(await service.load(), isEmpty);
    });

    test('rejects unsafe API origins before sending a request', () async {
      var requested = false;
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'file:///tmp/api',
        client: MockClient((_) async {
          requested = true;
          return http.Response('[]', 200);
        }),
      );

      await expectLater(
        service.load(),
        throwsA(isA<FormatException>()),
      );
      expect(requested, isFalse);
    });

    test('reports unavailable API responses', () async {
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'http://localhost:8080',
        client: MockClient((_) async => http.Response('unavailable', 503)),
      );

      await expectLater(
        service.load(),
        throwsA(isA<Exception>()),
      );
    });

    test('rejects a non-list catalogue response', () async {
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'http://localhost:8080',
        client: MockClient((_) async => http.Response('{"items":[]}', 200)),
      );

      await expectLater(
        service.load(),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects mixed lists instead of silently dropping invalid entries', () async {
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'http://localhost:8080',
        client: MockClient(
          (_) async => http.Response('[{"id":"valid"}, null, {"id":"also-valid"}]', 200),
        ),
      );

      await expectLater(
        service.load(),
        throwsA(isA<FormatException>()),
      );
    });

    test('returns an immutable catalogue snapshot', () async {
      final service = CreatorMarketplaceCatalogService(
        baseUrl: 'http://localhost:8080',
        client: MockClient(
          (_) async => http.Response('[{"id":"course-1"}]', 200),
        ),
      );

      final courses = await service.load();

      expect(
        () => courses.add({'id': 'course-2'}),
        throwsUnsupportedError,
      );
    });
  });
}
