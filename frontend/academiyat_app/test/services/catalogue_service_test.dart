import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../lib/models/catalogue.dart';
import '../../lib/services/catalogue_cache.dart';
import '../../lib/services/catalogue_service.dart';

const _livePayload = {
  'academies': [
    {
      'id': 'languages',
      'title': {'ar': 'أكاديمية اللغات', 'en': 'Languages Academy'},
      'stage': 'professional',
    }
  ],
  'courses': [
    {
      'id': 'turkish-a1',
      'academyId': 'languages',
      'title': {'ar': 'التركية للمبتدئين', 'en': 'Turkish A1'},
    }
  ],
};

class _MemoryCatalogueCache extends CatalogueCache {
  _MemoryCatalogueCache({
    this.cached,
    this.failSave = false,
    this.failRead = false,
  }) : super(
          readValue: (_) async => null,
          writeValue: (_, __) async {},
        );

  Catalogue? cached;
  final bool failSave;
  final bool failRead;
  int saveCount = 0;
  int readCount = 0;

  @override
  Future<void> save(Catalogue catalogue) async {
    saveCount++;
    if (failSave) throw StateError('cache storage unavailable');
    cached = catalogue;
  }

  @override
  Future<Catalogue?> read() async {
    readCount++;
    if (failRead) throw StateError('cache read failed');
    return cached;
  }
}

Catalogue _cachedCatalogue() => Catalogue.fromJson({
      'academies': [
        {
          'id': 'cached-academy',
          'title': {'ar': 'بيانات محفوظة'},
          'stage': 'basic',
        }
      ],
      'courses': [
        {'id': 'cached-course', 'academyId': 'cached-academy'}
      ],
    });

void main() {
  group('CatalogueService offline cache behavior', () {
    test('returns live catalogue when writing the offline cache fails',
        () async {
      final cache = _MemoryCatalogueCache(failSave: true);
      final service = CatalogueService(
        baseUrl: 'https://api.example.test',
        cache: cache,
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/catalog/courses');
          return http.Response.bytes(utf8.encode(jsonEncode(_livePayload)), 200);
        }),
      );

      final catalogue = await service.load();

      expect(catalogue.courses.single['id'], 'turkish-a1');
      expect(catalogue.academies.single.id, 'languages');
      expect(cache.saveCount, 1);
      expect(cache.readCount, 0);
    });

    test('falls back to the last cached catalogue when network fails',
        () async {
      final cache = _MemoryCatalogueCache(cached: _cachedCatalogue());
      final service = CatalogueService(
        baseUrl: 'https://api.example.test',
        cache: cache,
        client: MockClient((_) async => http.Response('unavailable', 503)),
      );

      final catalogue = await service.load();

      expect(catalogue.courses.single['id'], 'cached-course');
      expect(cache.readCount, 1);
    });

    test('does not read the cache when fallback is explicitly disabled',
        () async {
      final cache = _MemoryCatalogueCache(cached: _cachedCatalogue());
      final service = CatalogueService(
        baseUrl: 'https://api.example.test',
        cache: cache,
        client: MockClient((_) async => http.Response('unavailable', 503)),
      );

      await expectLater(
        service.load(allowCacheFallback: false),
        throwsA(isA<Exception>()),
      );
      expect(cache.readCount, 0);
    });

    test('returns cached catalogue when the server response is malformed',
        () async {
      final cache = _MemoryCatalogueCache(cached: _cachedCatalogue());
      final service = CatalogueService(
        baseUrl: 'https://api.example.test',
        cache: cache,
        client: MockClient((_) async => http.Response('not-json', 200)),
      );

      final catalogue = await service.load();

      expect(catalogue.courses.single['id'], 'cached-course');
      expect(cache.readCount, 1);
    });

    test('does not turn a cache read failure into an empty catalogue',
        () async {
      final cache = _MemoryCatalogueCache(failRead: true);
      final service = CatalogueService(
        baseUrl: 'https://api.example.test',
        cache: cache,
        client: MockClient((_) async => http.Response('unavailable', 503)),
      );

      await expectLater(
        service.load(),
        throwsA(predicate((error) =>
            error is Exception && error.toString().contains('503'))),
      );
    });
  });
}
