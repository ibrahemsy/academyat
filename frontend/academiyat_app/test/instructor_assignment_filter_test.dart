import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  final instructors = <Map<String, dynamic>>[
    {
      'email': 'zoe@example.org',
      'membershipStatus': 'active',
      'assignedCourseIds': ['math', 'science'],
    },
    {
      'email': 'adam@example.org',
      'membershipStatus': 'pending',
      'assignedCourseIds': ['math'],
    },
    {
      'email': 'maya@example.org',
      'membershipStatus': 'active',
      'assignedCourseIds': <String>[],
    },
    {
      'email': 'nour@example.org',
      'membershipStatus': 'revoked',
      'assignedCourseIds': ['history', 'geography'],
    },
  ];

  test('searches instructor emails case-insensitively', () {
    final result = filterInstructorAssignments(instructors, query: 'MAYA@');
    expect(result.map((item) => item['email']), ['maya@example.org']);
  });

  test('filters by membership status without hiding revoked memberships by default', () {
    expect(
      filterInstructorAssignments(instructors, membershipStatus: 'active')
          .map((item) => item['email']),
      ['maya@example.org', 'zoe@example.org'],
    );
    expect(filterInstructorAssignments(instructors), hasLength(4));
    expect(
      filterInstructorAssignments(instructors, membershipStatus: 'revoked')
          .single['email'],
      'nour@example.org',
    );
  });

  test('sorts by descending course assignments with email tie-breaker', () {
    final result = filterInstructorAssignments(instructors, sort: 'assignments');
    expect(result.map((item) => item['email']), [
      'nour@example.org',
      'zoe@example.org',
      'adam@example.org',
      'maya@example.org',
    ]);
  });

  test('sorts by membership status then email', () {
    final result = filterInstructorAssignments(instructors, sort: 'status');
    expect(result.map((item) => item['email']), [
      'maya@example.org',
      'zoe@example.org',
      'adam@example.org',
      'nour@example.org',
    ]);
  });

  test('combines search and status filters and does not mutate source list', () {
    final originalOrder = instructors.map((item) => item['email']).toList();
    final result = filterInstructorAssignments(
      instructors,
      query: 'example.org',
      membershipStatus: 'active',
      sort: 'email',
    );
    expect(result.map((item) => item['email']), [
      'maya@example.org',
      'zoe@example.org',
    ]);
    expect(instructors.map((item) => item['email']).toList(), originalOrder);
  });

  test('returns an empty list when no instructor matches', () {
    expect(filterInstructorAssignments(instructors, query: 'missing'), isEmpty);
  });
}
