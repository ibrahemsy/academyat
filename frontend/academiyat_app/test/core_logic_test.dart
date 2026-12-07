import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart' as app;

void main() {
  group('payment URL validation', () {
    test('accepts an absolute HTTPS checkout URL without credentials', () {
      expect(
        app.isSafePaymentCheckoutUrl('https://payments.example/checkout?id=123'),
        isTrue,
      );
    });

    test('rejects insecure, malformed, credentialed and oversized URLs', () {
      expect(app.isSafePaymentCheckoutUrl('http://payments.example/pay'), isFalse);
      expect(
        app.isSafePaymentCheckoutUrl('https://user:pass@payments.example/pay'),
        isFalse,
      );
      expect(app.isSafePaymentCheckoutUrl('not a url'), isFalse);
      final oversizedPath = List<String>.filled(2050, 'x').join();
      expect(
        app.isSafePaymentCheckoutUrl('https://example.com/$oversizedPath'),
        isFalse,
      );
      expect(app.isSafePaymentCheckoutUrl(null), isFalse);
    });
  });

  group('creator referral links', () {
    test('normalizes the code and preserves existing query parameters', () {
      final uri = app.buildCreatorReferralShareUri(
        baseUri: Uri.parse('https://academy.example/courses?lang=ar#old'),
        code: List<String>.filled(32, 'A').join(),
      );

      expect(uri, isNotNull);
      expect(uri!.queryParameters['lang'], 'ar');
      expect(uri.queryParameters['ref'], List<String>.filled(32, 'a').join());
      expect(uri.fragment, isEmpty);
    });

    test('rejects referral codes with an invalid length or characters', () {
      expect(
        app.buildCreatorReferralShareUri(
          baseUri: Uri.parse('https://academy.example'),
          code: 'short',
        ),
        isNull,
      );
      expect(
        app.buildCreatorReferralShareUri(
          baseUri: Uri.parse('https://academy.example'),
          code: List<String>.filled(32, 'z').join(),
        ),
        isNull,
      );
    });
  });

  group('learning progress calculations', () {
    test('clamps playback progress and never reports 100 before completion', () {
      expect(
        app.lessonPlaybackPercent(
          const Duration(milliseconds: 1999),
          const Duration(milliseconds: 2000),
        ),
        99.9,
      );
      expect(
        app.lessonPlaybackPercent(
          const Duration(seconds: 2),
          const Duration(seconds: 2),
          completed: true,
        ),
        100,
      );
      expect(
        app.lessonPlaybackPercent(Duration.zero, Duration.zero),
        0,
      );
    });

    test('requires tracked lessons before considering an enrollment complete', () {
      expect(
        app.isLearningEnrollmentProgressComplete({
          'trackedLessons': 0,
          'completedLessons': 0,
        }),
        isFalse,
      );
      expect(
        app.isLearningEnrollmentProgressComplete({
          'trackedLessons': 3,
          'completedLessons': 3,
        }),
        isTrue,
      );
    });

    test('calculates weighted progress by tracked lesson count', () {
      final result = app.calculateWeightedLearningProgress([
        {'trackedLessons': 1, 'averageProgressPercent': 100},
        {'trackedLessons': 3, 'averageProgressPercent': 0},
        {'trackedLessons': 0, 'averageProgressPercent': 80},
      ]);

      expect(result, 25);
    });

    test('clamps enrollment progress and respects enrollment state', () {
      expect(app.enrollmentProgressPercent({'averageProgressPercent': 120}), 100);
      expect(app.enrollmentProgressPercent({'averageProgressPercent': -5}), 0);
      expect(app.enrollmentProgressPercent({'averageProgressPercent': '50'}), 0);
      expect(app.canContinueEnrollment({'status': 'active'}), isTrue);
      expect(app.canContinueEnrollment({'status': 'pending'}), isFalse);
      expect(app.canRequestEnrollmentCertificate({'status': 'completed'}), isTrue);
      expect(app.canRequestEnrollmentCertificate({'status': 'pending'}), isFalse);
    });
  });

  group('assessment answer validation', () {
    test('detects unanswered questions and whitespace-only short answers', () {
      final missing = app.missingAssessmentQuestionIds(
        [
          {'id': 'q1', 'type': 'single_choice'},
          {'id': 'q2', 'type': 'multiple_choice'},
          {'id': 'q3', 'type': 'short_answer'},
        ],
        {
          'q1': {'a'},
          'q2': <String>{},
          'q3': {'   '},
        },
      );

      expect(missing, ['q2', 'q3']);
    });

    test('accepts non-empty short answers and ignores questions without IDs', () {
      final missing = app.missingAssessmentQuestionIds(
        [
          {'id': 'q1', 'type': 'short_answer'},
          {'type': 'single_choice'},
        ],
        {
          'q1': {'  answer  '},
        },
      );

      expect(missing, isEmpty);
    });
  });
}
