import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  final affiliations = <Map<String, dynamic>>[
    {
      'id': 'aff-001',
      'displayName': 'أحمد المدرّس',
      'email': 'ahmad@example.com',
      'userId': 'user-101',
      'academyId': 'languages',
      'status': 'active',
      'role': 'teacher',
    },
    {
      'id': 'aff-002',
      'displayName': 'سارة محمد',
      'email': 'sara@example.org',
      'userId': 'user-202',
      'academyId': 'programming',
      'status': 'suspended',
      'role': 'trainer',
    },
    {
      'id': 'aff-003',
      'displayName': 'محمود علي',
      'email': 'mahmoud@example.net',
      'userId': 'user-303',
      'academyId': 'languages',
      'status': 'active',
      'role': 'lecturer',
    },
    {
      'id': 'aff-004',
      'displayName': 'ليلى حسن',
      'email': 'layla@example.net',
      'userId': 'user-404',
      'academyId': 'school',
      'status': 'ended',
      'role': 'teacher',
    },
  ];

  test('returns every affiliation when search and filters are empty', () {
    expect(filterEducatorAffiliations(affiliations), hasLength(4));
    expect(
      filterEducatorAffiliations(
        affiliations,
        query: '   ',
        status: 'all',
        role: 'all',
      ),
      hasLength(4),
    );
  });

  test('searches Arabic display names after normalizing diacritics', () {
    final result = filterEducatorAffiliations(
      affiliations,
      query: 'أَحْمَد',
    );

    expect(result.map((item) => item['id']), ['aff-001']);
  });

  test('searches email addresses without case sensitivity', () {
    final result = filterEducatorAffiliations(
      affiliations,
      query: 'SARA@EXAMPLE.ORG',
    );

    expect(result.map((item) => item['id']), ['aff-002']);
  });

  test('searches account, academy, and affiliation identifiers', () {
    expect(
      filterEducatorAffiliations(affiliations, query: 'user-303')
          .map((item) => item['id']),
      ['aff-003'],
    );
    expect(
      filterEducatorAffiliations(affiliations, query: 'programming')
          .map((item) => item['id']),
      ['aff-002'],
    );
    expect(
      filterEducatorAffiliations(affiliations, query: 'aff-004')
          .map((item) => item['id']),
      ['aff-004'],
    );
  });

  test('filters by status and role independently', () {
    expect(
      filterEducatorAffiliations(affiliations, status: 'active')
          .map((item) => item['id']),
      ['aff-001', 'aff-003'],
    );
    expect(
      filterEducatorAffiliations(affiliations, role: 'teacher')
          .map((item) => item['id']),
      ['aff-001', 'aff-004'],
    );
  });

  test('combines search, status, and role filters', () {
    final result = filterEducatorAffiliations(
      affiliations,
      query: 'languages',
      status: 'active',
      role: 'lecturer',
    );

    expect(result.map((item) => item['id']), ['aff-003']);
  });

  test('matches all query terms regardless of order and repeated spaces', () {
    final result = filterEducatorAffiliations(
      affiliations,
      query: '  example   أَحْمَد  ',
    );

    expect(result.map((item) => item['id']), ['aff-001']);
  });

  test('returns an empty result when filters do not match', () {
    expect(
      filterEducatorAffiliations(
        affiliations,
        status: 'rejected',
        role: 'trainer',
      ),
      isEmpty,
    );
  });
}
