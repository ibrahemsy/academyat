import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('isLearningEnrollmentProgressComplete', () {
    test('marks a course complete when every tracked lesson is complete', () {
      expect(
        isLearningEnrollmentProgressComplete({
          'trackedLessons': 8,
          'completedLessons': 8,
          'status': 'active',
        }),
        isTrue,
      );
    });

    test('does not mark courses complete when lessons remain', () {
      expect(
        isLearningEnrollmentProgressComplete({
          'trackedLessons': 8,
          'completedLessons': 7,
        }),
        isFalse,
      );
    });

    test('does not treat a course with no published lessons as complete', () {
      expect(
        isLearningEnrollmentProgressComplete({
          'trackedLessons': 0,
          'completedLessons': 0,
        }),
        isFalse,
      );
    });

    test('does not treat missing or malformed progress as complete', () {
      expect(isLearningEnrollmentProgressComplete({}), isFalse);
      expect(
        isLearningEnrollmentProgressComplete({
          'trackedLessons': '8',
          'completedLessons': '8',
        }),
        isFalse,
      );
    });
  });

  group('enrollmentProgressPercent', () {
    test('returns the server-calculated progress percentage', () {
      expect(
        enrollmentProgressPercent({'averageProgressPercent': 37.5}),
        37.5,
      );
    });

    test('clamps values to the valid percentage range', () {
      expect(
        enrollmentProgressPercent({'averageProgressPercent': 140}),
        100,
      );
      expect(
        enrollmentProgressPercent({'averageProgressPercent': -12}),
        0,
      );
    });

    test('treats missing or non-numeric progress as zero', () {
      expect(enrollmentProgressPercent({}), 0);
      expect(
        enrollmentProgressPercent({'averageProgressPercent': '75'}),
        0,
      );
    });
  });
}
