import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  test('only active and completed enrollments can continue learning', () {
    expect(canContinueEnrollment({'status': 'active'}), isTrue);
    expect(canContinueEnrollment({'status': 'completed'}), isTrue);
    expect(canContinueEnrollment({'status': 'pending'}), isFalse);
    expect(canContinueEnrollment({'status': 'cancelled'}), isFalse);
    expect(canContinueEnrollment({'status': 'expired'}), isFalse);
  });

  test('certificate requests require every tracked lesson to be completed', () {
    expect(canRequestEnrollmentCertificate({
      'status': 'active', 'trackedLessons': 4, 'completedLessons': 3,
    }), isFalse);
    expect(canRequestEnrollmentCertificate({
      'status': 'active', 'trackedLessons': 4, 'completedLessons': 4,
    }), isTrue);
    expect(canRequestEnrollmentCertificate({
      'status': 'completed', 'trackedLessons': 4, 'completedLessons': 4,
    }), isTrue);
    expect(canRequestEnrollmentCertificate({
      'status': 'completed', 'trackedLessons': 0, 'completedLessons': 0,
    }), isFalse);
    expect(canRequestEnrollmentCertificate({'status': 'pending'}), isFalse);
    expect(canRequestEnrollmentCertificate({'status': 'cancelled'}), isFalse);
    expect(canRequestEnrollmentCertificate({'status': 'expired'}), isFalse);
  });

  test('weights course progress by the number of tracked lessons', () {
    final progress = calculateWeightedLearningProgress([
      {'trackedLessons': 2, 'averageProgressPercent': 100},
      {'trackedLessons': 8, 'averageProgressPercent': 0},
    ]);

    expect(progress, 20);
  });

  test('returns zero when no lesson progress has been tracked', () {
    expect(calculateWeightedLearningProgress([
      {'trackedLessons': 0, 'averageProgressPercent': 85},
      {'averageProgressPercent': 100},
    ]), 0);
  });

  test('clamps malformed progress percentages to the valid range', () {
    expect(calculateWeightedLearningProgress([
      {'trackedLessons': 1, 'averageProgressPercent': 140},
      {'trackedLessons': 1, 'averageProgressPercent': -20},
    ]), 50);
  });
}
