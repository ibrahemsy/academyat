import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('canRequestEnrollmentCertificate', () {
    test('allows active and completed enrollments to request server validation', () {
      expect(canRequestEnrollmentCertificate({'status': 'active'}), isTrue);
      expect(canRequestEnrollmentCertificate({'status': 'completed'}), isTrue);
    });

    test('rejects pending, cancelled, expired, and unknown states', () {
      for (final status in ['pending', 'cancelled', 'expired', 'unknown']) {
        expect(
          canRequestEnrollmentCertificate({'status': status}),
          isFalse,
          reason: 'status=$status must not qualify for certificate issuance',
        );
      }
    });

    test('fails closed when status is missing or null', () {
      expect(canRequestEnrollmentCertificate({}), isFalse);
      expect(canRequestEnrollmentCertificate({'status': null}), isFalse);
    });
  });


  group('missingAssessmentQuestionIds', () {
    test('requires answers for single and multiple choice questions', () {
      final questions = [
        {'id': 'single', 'type': 'single_choice'},
        {'id': 'multi', 'type': 'multiple_choice'},
      ];
      expect(
        missingAssessmentQuestionIds(questions, {
          'single': {'A'},
        }),
        ['multi'],
      );
    });

    test('treats whitespace-only short answers as unanswered', () {
      final questions = [
        {'id': 'short', 'type': 'short_answer'},
        {'id': 'answered', 'type': 'short_answer'},
      ];
      expect(
        missingAssessmentQuestionIds(questions, {
          'short': {'  \\n  '},
          'answered': {'A considered response'},
        }),
        ['short'],
      );
    });

    test('ignores malformed questions without an identifier', () {
      expect(
        missingAssessmentQuestionIds([
          {'type': 'single_choice'},
          {'id': 'valid', 'type': 'single_choice'},
        ], {}),
        ['valid'],
      );
    });
  });

  group('calculateWeightedLearningProgress', () {
    test('weights progress by tracked lesson count', () {
      final progress = calculateWeightedLearningProgress([
        {'trackedLessons': 2, 'averageProgressPercent': 50},
        {'trackedLessons': 6, 'averageProgressPercent': 100},
      ]);
      expect(progress, closeTo(87.5, 0.001));
    });

    test('ignores entries with no tracked lessons and clamps invalid progress', () {
      final progress = calculateWeightedLearningProgress([
        {'trackedLessons': 0, 'averageProgressPercent': 100},
        {'trackedLessons': 2, 'averageProgressPercent': 150},
        {'trackedLessons': 2, 'averageProgressPercent': -20},
      ]);
      expect(progress, closeTo(50, 0.001));
    });

    test('returns zero when there are no tracked lessons', () {
      expect(
        calculateWeightedLearningProgress([
          {'trackedLessons': 0, 'averageProgressPercent': 80},
        ]),
        0,
      );
    });
  });

  group('lessonPlaybackPercent', () {
    test('never reports 100 percent before explicit completion', () {
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 99),
          const Duration(seconds: 100),
        ),
        closeTo(99, 0.001),
      );
    });

    test('reports 100 percent for completed lessons', () {
      expect(
        lessonPlaybackPercent(
          const Duration(seconds: 10),
          const Duration(seconds: 100),
          completed: true,
        ),
        100,
      );
    });

    test('handles unknown or zero duration safely', () {
      expect(
        lessonPlaybackPercent(Duration.zero, Duration.zero),
        0,
      );
    });
  });

  group('canContinueEnrollment', () {
    test('allows active and completed enrollments only', () {
      expect(canContinueEnrollment({'status': 'active'}), isTrue);
      expect(canContinueEnrollment({'status': 'completed'}), isTrue);
      expect(canContinueEnrollment({'status': 'pending'}), isFalse);
      expect(canContinueEnrollment({'status': 'cancelled'}), isFalse);
    });
  });
}
