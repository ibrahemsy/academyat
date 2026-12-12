import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart' as app;

void main() {
  group('API origin policy', () {
    test('uses the Android emulator host when no development override exists', () {
      expect(
        app.resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
          requireHttps: false,
        ),
        'http://10.0.2.2:8080',
      );
    });

    test('normalizes trailing slashes on a configured API origin', () {
      expect(
        app.resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'https://api.example.test///',
          requireHttps: true,
        ),
        'https://api.example.test',
      );
    });

    test('rejects credentials, query strings, and fragments', () {
      for (final value in [
        'https://user:secret@api.example.test',
        'https://api.example.test?debug=true',
        'https://api.example.test#fragment',
      ]) {
        expect(
          () => app.resolveApiBaseUrl(
            isWeb: true,
            platform: TargetPlatform.linux,
            configured: value,
            requireHttps: false,
          ),
          throwsArgumentError,
        );
      }
    });

    test('requires HTTPS for release configuration', () {
      expect(
        () => app.resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.linux,
          configured: 'http://api.example.test',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });
  });

  group('media stream URL policy', () {
    const api = 'https://api.example.test';
    const path =
        '/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream';

    test('accepts a same-origin stream with one non-empty access token', () {
      final uri = app.validateMediaStreamUri(
        apiUrl: api,
        streamUrl: '$api$path?token=short-lived-token',
        requireHttps: true,
      );
      expect(uri.path, path);
    });

    test('rejects cross-origin, insecure, and unrelated paths', () {
      for (final value in [
        'https://other.example.test$path',
        'http://api.example.test$path',
        '$api/other/path',
        '$api$path?token=one&token=two',
        '$api$path?redirect=https://evil.example.test',
      ]) {
        expect(
          () => app.validateMediaStreamUri(
            apiUrl: api,
            streamUrl: value,
            requireHttps: true,
          ),
          throwsFormatException,
        );
      }
    });
  });

  group('learning progress calculations', () {
    test('clamps lesson playback progress and honors completion', () {
      expect(
        app.lessonPlaybackPercent(
          const Duration(seconds: 30),
          const Duration(seconds: 60),
        ),
        50,
      );
      expect(
        app.lessonPlaybackPercent(
          const Duration(seconds: 90),
          const Duration(seconds: 60),
        ),
        99.9,
      );
      expect(
        app.lessonPlaybackPercent(
          Duration.zero,
          Duration.zero,
          completed: true,
        ),
        100,
      );
    });

    test('weights enrollment progress by tracked lesson count', () {
      final progress = app.calculateWeightedLearningProgress([
        {'trackedLessons': 2, 'averageProgressPercent': 50},
        {'trackedLessons': 6, 'averageProgressPercent': 100},
        {'trackedLessons': 0, 'averageProgressPercent': 0},
      ]);
      expect(progress, closeTo(87.5, 0.0001));
    });

    test('returns zero when no lessons are tracked and clamps invalid percentages', () {
      expect(
        app.calculateWeightedLearningProgress([
          {'trackedLessons': 0, 'averageProgressPercent': 100},
        ]),
        0,
      );
      expect(
        app.calculateWeightedLearningProgress([
          {'trackedLessons': 1, 'averageProgressPercent': 150},
        ]),
        100,
      );
    });
  });
}
