import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('resolveApiBaseUrl', () {
    test('uses the configured HTTPS origin in release builds', () {
      expect(
        resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          configured: 'https://api.example.org/',
          requireHttps: true,
        ),
        'https://api.example.org',
      );
    });

    test('rejects credentials, query strings, and fragments', () {
      for (final value in [
        'https://user:password@api.example.org',
        'https://api.example.org?tenant=other',
        'https://api.example.org#fragment',
        'file:///tmp/api',
      ]) {
        expect(
          () => resolveApiBaseUrl(
            isWeb: true,
            platform: TargetPlatform.windows,
            configured: value,
            requireHttps: false,
          ),
          throwsArgumentError,
          reason: value,
        );
      }
    });

    test('requires HTTPS and an explicit origin in release builds', () {
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          configured: 'http://api.example.org',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          requireHttps: true,
        ),
        throwsStateError,
      );
    });
  });

  group('validateMediaStreamUri', () {
    const apiUrl = 'https://api.example.org';
    const assetId = '12345678-1234-1234-1234-123456789abc';
    const path = '/api/v1/media/$assetId/stream';

    test('accepts a same-origin stream with one non-empty PDF token', () {
      final uri = validateMediaStreamUri(
        apiUrl: apiUrl,
        streamUrl: '$apiUrl$path?token=short-lived',
      );
      expect(uri.path, path);
      expect(uri.queryParameters['token'], 'short-lived');
    });

    test('accepts same-origin native video URL without query token', () {
      final uri = validateMediaStreamUri(
        apiUrl: apiUrl,
        streamUrl: '$apiUrl$path',
      );
      expect(uri.query, isEmpty);
    });

    test('rejects cross-origin, downgraded, and malformed stream URLs', () {
      final invalid = [
        'https://attacker.example$path',
        'http://api.example.org$path',
        'https://api.example.org.evil.test$path',
        'https://user@api.example.org$path',
        'https://api.example.org?tenant=attacker$path',
        'https://api.example.org#fragment$path',
        'https://api.example.org$path#fragment',
        'https://api.example.org$path?token=one&token=two',
        'https://api.example.org$path?token=',
        'https://api.example.org$path?token=one&redirect=https://evil.test',
        'https://api.example.org/api/v1/media/not-a-guid/stream',
      ];

      for (final streamUrl in invalid) {
        expect(
          () => validateMediaStreamUri(apiUrl: apiUrl, streamUrl: streamUrl),
          throwsFormatException,
          reason: streamUrl,
        );
      }
    });

    test('can enforce HTTPS independently of build mode', () {
      expect(
        () => validateMediaStreamUri(
          apiUrl: 'http://api.example.org',
          streamUrl: 'http://api.example.org$path',
          requireHttps: true,
        ),
        throwsFormatException,
      );
    });

    test('requires the exact API origin including port', () {
      expect(
        () => validateMediaStreamUri(
          apiUrl: apiUrl,
          streamUrl: 'https://api.example.org:8443$path',
        ),
        throwsFormatException,
      );
    });
  });
  group('learning progress calculations', () {
    test('playback percentage remains below completion until explicitly completed', () {
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 99),
          const Duration(seconds: 100),
        ),
        closeTo(99.0, 0.001),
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
          const Duration(seconds: 100),
          const Duration(seconds: 100),
          completed: true,
        ),
        100,
      );
    });

    test('playback handles zero duration and clamps out-of-range positions', () {
      expect(
        lessonPlaybackPercent(Duration.zero, Duration.zero),
        0,
      );
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 120),
          const Duration(seconds: 100),
        ),
        99.9,
      );
    });

    test('enrollment progress is weighted by tracked lesson count', () {
      expect(
        calculateWeightedLearningProgress([
          {'trackedLessons': 2, 'averageProgressPercent': 50},
          {'trackedLessons': 6, 'averageProgressPercent': 100},
        ]),
        87.5,
      );
    });

    test('ignores enrollments without tracked lessons and clamps invalid percentages', () {
      expect(
        calculateWeightedLearningProgress([
          {'trackedLessons': 0, 'averageProgressPercent': 100},
          {'trackedLessons': 2, 'averageProgressPercent': 150},
          {'trackedLessons': 2, 'averageProgressPercent': -20},
        ]),
        50,
      );
      expect(calculateWeightedLearningProgress([]), 0);
    });
  });

  group('buildCertificatePageUri', () {
    test('builds a local certificate page URL with encoded certificate data', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://api.example.org/v1/',
        certificateNumber: 'CERT 2026/001',
      );
      expect(uri.toString(), contains('/v1/certificate.html?'));
      expect(uri.queryParameters['api'], 'https://api.example.org/v1');
      expect(uri.queryParameters['code'], 'CERT 2026/001');
    });

    test('rejects unsafe API origins and certificate page fragments', () {
      for (final apiUrl in [
        'https://user@api.example.org',
        'https://api.example.org?tenant=other',
        'https://api.example.org#fragment',
        'file:///tmp/api',
      ]) {
        expect(
          () => buildCertificatePageUri(
            apiUrl: apiUrl,
            certificateNumber: 'CERT-001',
          ),
          throwsArgumentError,
          reason: apiUrl,
        );
      }

      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.example.org',
          certificateNumber: 'CERT-001',
          pageUrl: 'https://certs.example.org/view.html#untrusted',
        ),
        throwsArgumentError,
      );
    });

    test('release certificate URLs reject an HTTP API origin', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'http://api.example.org',
          certificateNumber: 'CERT-001',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });

    test('can enforce HTTPS for certificate pages independently of build mode', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.example.org',
          certificateNumber: 'CERT-001',
          pageUrl: 'http://certs.example.org/view.html',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });

    test('rejects an empty certificate number', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.example.org',
          certificateNumber: '  ',
        ),
        throwsArgumentError,
      );
    });
  });

}
