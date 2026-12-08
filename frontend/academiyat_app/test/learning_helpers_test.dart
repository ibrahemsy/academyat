import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/core/learning_helpers.dart';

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
