import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  final enrollments = <Map<String, dynamic>>[
    {'academyId': 'programming', 'courseId': 'flutter-basics', 'status': 'active'},
    {'academyId': 'design', 'courseId': 'ui-foundations', 'status': 'completed'},
    {'academyId': 'programming', 'courseId': 'api-development', 'status': 'pending'},
    {'academyId': 'language', 'courseId': 'english-a1', 'status': 'cancelled'},
  ];
  final titles = {
    'programming:flutter-basics': 'أساسيات Flutter',
    'design:ui-foundations': 'مبادئ تصميم الواجهات',
    'programming:api-development': 'تطوير واجهات API',
    'language:english-a1': 'اللغة الإنجليزية للمبتدئين',
  };

  test('allows learners to reopen active and completed courses', () {
    expect(canContinueEnrollment({'status': 'active'}), isTrue);
    expect(canContinueEnrollment({'status': 'completed'}), isTrue);
  });

  test('does not allow learners to open pending or cancelled courses', () {
    expect(canContinueEnrollment({'status': 'pending'}), isFalse);
    expect(canContinueEnrollment({'status': 'cancelled'}), isFalse);
    expect(canContinueEnrollment({'status': 'expired'}), isFalse);
    expect(canContinueEnrollment({'status': 'revoked'}), isFalse);
  });

  test('shows every enrollment when no filters are selected', () {
    expect(
      filterLearningEnrollments(enrollments, courseTitles: titles),
      hasLength(4),
    );
  });

  test('filters by enrollment status', () {
    final result = filterLearningEnrollments(
      enrollments,
      status: 'active',
      courseTitles: titles,
    );

    expect(result, hasLength(1));
    expect(result.single['courseId'], 'flutter-basics');
  });

  test('searches localized course titles case-insensitively', () {
    final result = filterLearningEnrollments(
      enrollments,
      query: 'flutter',
      courseTitles: titles,
    );

    expect(result, hasLength(1));
    expect(result.single['courseId'], 'flutter-basics');
  });

  test('searches academy and course identifiers when a title is unavailable', () {
    final result = filterLearningEnrollments(
      enrollments,
      query: 'programming',
    );

    expect(result, hasLength(2));
  });

  test('combines text and status filters', () {
    final result = filterLearningEnrollments(
      enrollments,
      query: 'api',
      status: 'pending',
      courseTitles: titles,
    );

    expect(result, hasLength(1));
    expect(result.single['courseId'], 'api-development');
  });

  test('searches the enrollment title when no catalogue title map is supplied', () {
    final result = filterLearningEnrollments(
      [
        {
          'academyId': 'design',
          'courseId': 'ui-foundations',
          'title': {'ar': 'مبادئ تصميم الواجهات', 'en': 'UI foundations'},
          'status': 'active',
        },
      ],
      query: 'foundations',
    );

    expect(result, hasLength(1));
  });

  test('searches the instructor display name', () {
    final result = filterLearningEnrollments(
      [
        {
          'academyId': 'design',
          'courseId': 'ui-foundations',
          'title': 'UI foundations',
          'creatorDisplayName': 'Mona Ibrahim',
          'status': 'active',
        },
      ],
      query: 'mona',
    );

    expect(result, hasLength(1));
  });

  test('filters refunded enrollments by their persisted revoked status', () {
    final result = filterLearningEnrollments(
      [
        {'academyId': 'design', 'courseId': 'ui-foundations', 'status': 'revoked'},
        {'academyId': 'design', 'courseId': 'ux-basics', 'status': 'active'},
      ],
      status: 'revoked',
    );

    expect(result, hasLength(1));
    expect(result.single['courseId'], 'ui-foundations');
  });

  test('returns no matches for unknown search terms', () {
    expect(
      filterLearningEnrollments(
        enrollments,
        query: 'not-a-real-course',
        courseTitles: titles,
      ),
      isEmpty,
    );
  });
}
