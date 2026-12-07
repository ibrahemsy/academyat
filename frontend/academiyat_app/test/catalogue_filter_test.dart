import 'package:academiyat_app/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('filterCourseCatalogue', () {
    final courses = <Map<String, dynamic>>[
      {
        'id': 'flutter-intro',
        'academyId': 'programming',
        'stage': 'professional',
        'title': {'ar': 'مقدمة فلاتر', 'en': 'Flutter introduction'},
        'description': {'ar': 'تعلم بناء تطبيقات الهاتف'},
      },
      {
        'id': 'math-basic',
        'academyId': 'basic-school',
        'stage': 'basic',
        'title': {'ar': 'الرياضيات الأساسية', 'en': 'Basic mathematics'},
        'description': {'ar': 'الحساب والهندسة'},
      },
      {
        'id': 'flutter-advanced',
        'academyId': 'programming',
        'stage': 'professional',
        'title': {'ar': 'فلاتر متقدم', 'en': 'Advanced Flutter'},
        'description': {'ar': 'تطبيقات متقدمة'},
      },
      {
        'id': 'science-secondary',
        'academyId': 'secondary-school',
        'stage': 'secondary',
        'title': {'ar': 'العلوم', 'en': 'Science'},
        'description': {'ar': 'الفيزياء والكيمياء'},
      },
    ];

    test('returns the complete catalogue when no filters are active', () {
      expect(filterCourseCatalogue(courses), hasLength(4));
    });

    test('applies stage and academy filters together', () {
      final result = filterCourseCatalogue(
        courses,
        stage: 'professional',
        academyId: 'programming',
      );

      expect(
        result.map((course) => course['id']),
        ['flutter-intro', 'flutter-advanced'],
      );
    });

    test('does not include courses from another stage for the same academy', () {
      final result = filterCourseCatalogue(
        courses,
        stage: 'basic',
        academyId: 'programming',
      );

      expect(result, isEmpty);
    });

    test('searches localized titles and descriptions without case sensitivity', () {
      expect(
        filterCourseCatalogue(courses, query: 'FLUTTER')
            .map((course) => course['id']),
        ['flutter-intro', 'flutter-advanced'],
      );
      expect(
        filterCourseCatalogue(courses, query: 'الهندسة')
            .map((course) => course['id']),
        ['math-basic'],
      );
    });

    test('searches course identifiers and academy identifiers', () {
      expect(
        filterCourseCatalogue(courses, query: 'science-secondary')
            .map((course) => course['id']),
        ['science-secondary'],
      );
      expect(
        filterCourseCatalogue(courses, query: 'programming')
            .map((course) => course['id']),
        ['flutter-intro', 'flutter-advanced'],
      );
    });
  });
}
