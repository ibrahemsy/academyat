import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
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

  test('ignores malformed and non-finite progress values safely', () {
    expect(
      calculateWeightedLearningProgress([
        {'trackedLessons': 'many', 'averageProgressPercent': 100},
        {'trackedLessons': 2, 'averageProgressPercent': double.nan},
        {'trackedLessons': 2, 'averageProgressPercent': double.infinity},
        {'trackedLessons': double.infinity, 'averageProgressPercent': 100},
        {'trackedLessons': -4, 'averageProgressPercent': 100},
      ]),
      0,
    );
  });

  test('does not truncate fractional or string lesson counts', () {
    expect(
      calculateWeightedLearningProgress([
        {'trackedLessons': 1.5, 'averageProgressPercent': 100},
        {'trackedLessons': '2', 'averageProgressPercent': 100},
        {'trackedLessons': 2, 'averageProgressPercent': 50},
      ]),
      50,
    );
  });

  test('ignores implausibly large lesson counts before weighted arithmetic', () {
    expect(
      calculateWeightedLearningProgress([
        {'trackedLessons': 1000001, 'averageProgressPercent': 100},
        {'trackedLessons': 2, 'averageProgressPercent': 25},
      ]),
      25,
    );
  });

  test('keeps the weighted mean stable across many course records', () {
    final records = List.generate(
      1000,
      (index) => {
        'trackedLessons': 1000000,
        'averageProgressPercent': index.isEven ? 20 : 80,
      },
    );

    expect(calculateWeightedLearningProgress(records), closeTo(50, 1e-9));
  });

  test('clamps malformed progress percentages to the valid range', () {
    expect(calculateWeightedLearningProgress([
      {'trackedLessons': 1, 'averageProgressPercent': 140},
      {'trackedLessons': 1, 'averageProgressPercent': -20},
    ]), 50);
  });
  test('resolves the active enrollment for the exact academy and course', () {
    final enrollments = [
      {
        'enrollmentId': 'other-academy',
        'academyId': 'academy-b',
        'courseId': 'course-a',
        'status': 'active',
      },
      {
        'enrollmentId': 'completed-course',
        'academyId': 'academy-a',
        'courseId': 'course-a',
        'status': 'completed',
      },
      {
        'enrollmentId': 'matching-enrollment',
        'academyId': 'academy-a',
        'courseId': 'course-a',
        'status': 'active',
      },
    ];

    expect(
      findActiveEnrollmentId(
        enrollments,
        academyId: 'academy-a',
        courseId: 'course-a',
      ),
      'matching-enrollment',
    );
  });

  test('does not resolve an enrollment from another course or invalid identity', () {
    final enrollments = [
      {
        'enrollmentId': 'other-course',
        'academyId': 'academy-a',
        'courseId': 'course-b',
        'status': 'active',
      },
      {
        'enrollmentId': 'missing-id',
        'academyId': 'academy-a',
        'courseId': 'course-a',
        'status': 'active',
      },
    ];

    expect(
      findActiveEnrollmentId(
        enrollments,
        academyId: 'academy-a',
        courseId: 'course-a',
      ),
      isNull,
    );
    expect(
      findActiveEnrollmentId(
        enrollments,
        academyId: ' ',
        courseId: 'course-a',
      ),
      isNull,
    );
  });

}
