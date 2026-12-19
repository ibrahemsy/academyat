import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('API endpoint configuration', () {
    test('normalizes trailing slashes from an explicit endpoint', () {
      expect(
        resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'https://api.example.test///',
          requireHttps: true,
        ),
        'https://api.example.test',
      );
    });

    test('rejects credentials and URL query parameters', () {
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'https://user:secret@api.example.test',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'https://api.example.test?token=secret',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });

    test('requires HTTPS for release configuration', () {
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'http://api.example.test',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Academy catalogue models', () {
    test('preserves academy identity and stage for typed UI selection', () {
      final catalogue = Catalogue.fromJson({
        'academies': [
          {
            'id': 'languages',
            'title': {'ar': 'أكاديمية اللغات', 'en': 'Languages Academy'},
            'stage': 'professional',
          },
        ],
        'courses': [],
      });

      expect(catalogue.academies, hasLength(1));
      expect(catalogue.academies.single.id, 'languages');
      expect(catalogue.academies.single.stage, 'professional');
      expect(catalogue.academies.single.arabicTitle, 'أكاديمية اللغات');
    });
  });

  group('Academy member email validation', () {
    test('accepts a normal account email and trims surrounding spaces', () {
      expect(isValidAcademyMemberEmail('student@example.com'), isTrue);
      expect(isValidAcademyMemberEmail('  teacher.name+academy@example.org  '), isTrue);
    });

    test('rejects empty, malformed, whitespace and oversized addresses', () {
      expect(isValidAcademyMemberEmail(''), isFalse);
      expect(isValidAcademyMemberEmail('student'), isFalse);
      expect(isValidAcademyMemberEmail('student@@example.com'), isFalse);
      expect(isValidAcademyMemberEmail('student @example.com'), isFalse);
      expect(isValidAcademyMemberEmail('student@example'), isFalse);
      expect(isValidAcademyMemberEmail('a' * 255 + '@example.com'), isFalse);
    });
  });

  group('Academy selection after catalogue refresh', () {
    test('clears a selection when its academy is no longer available', () {
      final academies = [
        Academy.fromJson({
          'id': 'languages',
          'title': {'ar': 'اللغات'},
          'stage': 'professional',
        }),
      ];

      expect(resolveSelectedAcademyId(academies, 'languages'), 'languages');
      expect(resolveSelectedAcademyId(academies, 'programming'), isNull);
      expect(resolveSelectedAcademyId(academies, null), isNull);
    });
  });

  group('Learning progress calculations', () {
    test('does not mark an unfinished lesson as fully complete', () {
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 99),
          const Duration(seconds: 100),
        ),
        99.0,
      );
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 100),
          const Duration(seconds: 100),
        ),
        99.9,
      );
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 1),
          const Duration(seconds: 100),
          completed: true,
        ),
        100,
      );
    });

    test('weights course progress by tracked lesson count', () {
      final result = calculateWeightedLearningProgress([
        {'trackedLessons': 2, 'averageProgressPercent': 50},
        {'trackedLessons': 6, 'averageProgressPercent': 100},
        {'trackedLessons': 0, 'averageProgressPercent': 0},
      ]);
      expect(result, closeTo(87.5, 0.001));
    });

    test('returns zero when there are no tracked lessons', () {
      expect(
        calculateWeightedLearningProgress([
          {'trackedLessons': 0, 'averageProgressPercent': 100},
        ]),
        0,
      );
    });
  });

  group('Catalogue filtering and certificate links', () {
    test('filters by stage, academy, and localized title', () {
      final courses = [
        {
          'id': 'english-a1',
          'academyId': 'languages',
          'stage': 'professional',
          'title': {'ar': 'الإنجليزية للمبتدئين', 'en': 'English Beginner'},
        },
        {
          'id': 'python-1',
          'academyId': 'programming',
          'stage': 'university',
          'title': {'ar': 'بايثون', 'en': 'Python'},
        },
      ];

      expect(
        filterCourseCatalogue(
          courses,
          stage: 'professional',
          academyId: 'languages',
          query: 'الإنجليزية',
        ).map((course) => course['id']).toList(),
        ['english-a1'],
      );
      expect(
        filterCourseCatalogue(courses, query: 'PYTHON')
            .map((course) => course['id']).toList(),
        ['python-1'],
      );
    });

    test('encodes certificate number and API origin in the URL', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://api.example.test/',
        certificateNumber: 'AC/2026 001',
      );

      expect(uri.path, '/certificate.html');
      expect(uri.queryParameters['api'], 'https://api.example.test');
      expect(uri.queryParameters['code'], 'AC/2026 001');
    });

    test('rejects unsafe certificate page and API URLs', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.example.test',
          certificateNumber: 'AC-1',
          pageUrl: 'javascript:alert(1)',
        ),
        throwsArgumentError,
      );
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://user:secret@api.example.test',
          certificateNumber: 'AC-1',
        ),
        throwsArgumentError,
      );
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.example.test',
          certificateNumber: 'AC-1',
          pageUrl: 'https://user:secret@cert.example.test/certificate.html',
        ),
        throwsArgumentError,
      );
    });
  });
}
