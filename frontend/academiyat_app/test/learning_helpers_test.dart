import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:academiyat_app/core/learning_helpers.dart';
import 'package:academiyat_app/core/catalogue_models.dart';
import 'package:academiyat_app/core/catalogue_filter.dart';
import 'package:academiyat_app/features/catalogue/catalogue_service.dart';


class _FakeCatalogueClient extends http.BaseClient {
  _FakeCatalogueClient(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request.url.path, '/api/v1/catalog/courses');
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  group('calculateWeightedLearningProgress', () {
    test('weights course progress by tracked lesson count', () {
      final progress = calculateWeightedLearningProgress([
        {'trackedLessons': 10, 'averageProgressPercent': 50},
        {'trackedLessons': 2, 'averageProgressPercent': 100},
      ]);

      expect(progress, closeTo(58.333333, 0.0001));
    });

    test('ignores enrollments without tracked lessons', () {
      final progress = calculateWeightedLearningProgress([
        {'trackedLessons': 0, 'averageProgressPercent': 100},
        {'trackedLessons': 4, 'averageProgressPercent': 25},
      ]);

      expect(progress, 25);
    });

    test('returns zero when no lessons have been tracked', () {
      expect(
        calculateWeightedLearningProgress([
          {'trackedLessons': 0, 'averageProgressPercent': 80},
        ]),
        0,
      );
    });

    test('clamps invalid progress values to the supported range', () {
      final progress = calculateWeightedLearningProgress([
        {'trackedLessons': 1, 'averageProgressPercent': 150},
        {'trackedLessons': 1, 'averageProgressPercent': -20},
      ]);

      expect(progress, 50);
    });
  });


  group('formatMinorCurrency', () {
    test('formats standard two-decimal currencies', () {
      expect(formatMinorCurrency(1250, 'USD'), '12.50 USD');
      expect(formatMinorCurrency(123456789, 'eur'), '1,234,567.89 EUR');
    });

    test('respects zero and three decimal currency exponents', () {
      expect(formatMinorCurrency(1250, 'JPY'), '1,250 JPY');
      expect(formatMinorCurrency(1250, 'KWD'), '1.250 KWD');
    });

    test('pads fractional digits and handles negative values', () {
      expect(formatMinorCurrency(5, 'USD'), '0.05 USD');
      expect(formatMinorCurrency(-1250, 'USD'), '-12.50 USD');
    });
  });

  group('lessonPlaybackPercent', () {
    test('returns zero for an unknown or zero duration', () {
      expect(lessonPlaybackPercent(Duration(seconds: 10), Duration.zero), 0);
    });

    test('caps unfinished playback below completion', () {
      expect(
        lessonPlaybackPercent(Duration(seconds: 100), Duration(seconds: 100)),
        99.9,
      );
    });

    test('marks playback complete only when explicitly completed', () {
      expect(
        lessonPlaybackPercent(
          Duration.zero,
          Duration(minutes: 5),
          completed: true,
        ),
        100,
      );
    });
  });



  group('CatalogueService', () {
    test('loads and parses the academy catalogue', () async {
      final client = _FakeCatalogueClient(200, '''
        {
          "academies": [{"id": "languages", "title": {"ar": "اللغات"}}],
          "courses": [{"id": "english-a1"}]
        }
      ''');

      final catalogue = await CatalogueService(
        apiBaseUrl: 'https://api.example.test',
        client: client,
      ).load();

      expect(catalogue.academies.single.id, 'languages');
      expect(catalogue.courses.single['id'], 'english-a1');
    });

    test('reports non-success responses instead of parsing an error as a catalogue', () async {
      final client = _FakeCatalogueClient(503, '{"code":"service_unavailable"}');

      await expectLater(
        CatalogueService(
          apiBaseUrl: 'https://api.example.test',
          client: client,
        ).load(),
        throwsA(isA<Exception>()),
      );
    });

    test('rejects malformed catalogue JSON', () async {
      final client = _FakeCatalogueClient(200, '[]');

      await expectLater(
        CatalogueService(
          apiBaseUrl: 'https://api.example.test',
          client: client,
        ).load(),
        throwsA(isA<FormatException>()),
      );
    });
  });


  group('filterCourseCatalogue', () {
    final List<Map<String, dynamic>> courses = [
      {
        'id': 'english-a1',
        'academyId': 'languages',
        'stage': 'beginner',
        'title': {'ar': 'اللغة الإنجليزية', 'en': 'English'},
        'description': {'ar': 'المستوى الأول', 'en': 'First level'},
      },
      {
        'id': 'flutter-basics',
        'academyId': 'programming',
        'stage': 'professional',
        'title': {'ar': 'أساسيات فلاتر', 'en': 'Flutter basics'},
        'description': {'ar': 'تطوير التطبيقات', 'en': 'App development'},
      },
    ];

    test('filters by academy and stage', () {
      final result = filterCourseCatalogue(
        courses,
        academyId: 'languages',
        stage: 'beginner',
      );

      expect(result, hasLength(1));
      expect(result.single['id'], 'english-a1');
    });

    test('searches localized Arabic and English titles and descriptions', () {
      expect(
        filterCourseCatalogue(courses, query: 'الإنجليزية').single['id'],
        'english-a1',
      );
      expect(
        filterCourseCatalogue(courses, query: 'flutter').single['id'],
        'flutter-basics',
      );
      expect(
        filterCourseCatalogue(courses, query: 'app development').single['id'],
        'flutter-basics',
      );
    });

    test('returns all entries for an empty query when no filters are set', () {
      expect(filterCourseCatalogue(courses), hasLength(2));
    });
  });

  group('Catalogue.fromJson', () {
    test('parses academy and course records while applying safe defaults', () {
      final catalogue = Catalogue.fromJson({
        'academies': [
          {'id': 'programming', 'title': {'ar': 'البرمجة'}},
        ],
        'courses': [
          {'id': 'flutter-basics', 'status': 'published'},
        ],
      });

      expect(catalogue.academies, hasLength(1));
      expect(catalogue.academies.single.arabicTitle, 'البرمجة');
      expect(catalogue.academies.single.stage, 'professional');
      expect(catalogue.courses.single['id'], 'flutter-basics');
    });

    test('handles missing catalogue collections as empty lists', () {
      final catalogue = Catalogue.fromJson(const {});

      expect(catalogue.academies, isEmpty);
      expect(catalogue.courses, isEmpty);
    });
  });

  test('buildCertificatePageUri preserves and encodes certificate details', () {
    final uri = buildCertificatePageUri(
      apiUrl: 'https://academy.example/api///',
      certificateNumber: 'ACAD/2026 001',
    );

    expect(uri.path, '/api/certificate.html');
    expect(uri.queryParameters['api'], 'https://academy.example/api');
    expect(uri.queryParameters['code'], 'ACAD/2026 001');
  });
}
