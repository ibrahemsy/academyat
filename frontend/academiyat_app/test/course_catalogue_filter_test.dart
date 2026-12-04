import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  final courses = <Map<String, dynamic>>[
    {
      'id': 'english-a1',
      'academyId': 'languages',
      'stage': 'professional',
      'title': {'ar': 'الإنجليزية للمبتدئين', 'en': 'English for Beginners'},
      'description': {'ar': 'مستوى أول', 'en': 'Beginner level'},
    },
    {
      'id': 'python-basics',
      'academyId': 'programming',
      'stage': 'professional',
      'title': {'ar': 'أساسيات بايثون', 'en': 'Python Basics'},
      'description': {'ar': 'البرمجة من الصفر', 'en': 'Learn programming'},
    },
    {
      'id': 'math-grade-5',
      'academyId': 'school',
      'stage': 'basic',
      'title': {'ar': 'رياضيات الصف الخامس', 'en': 'Grade 5 Mathematics'},
      'description': {'ar': 'منهج الرياضيات', 'en': 'Mathematics curriculum'},
    },
  ];

  test('filters by academic stage', () {
    final result = filterCourseCatalogue(courses, stage: 'basic');
    expect(result.map((course) => course['id']), ['math-grade-5']);
  });

  test('filters by academy', () {
    final result = filterCourseCatalogue(courses, academyId: 'languages');
    expect(result.map((course) => course['id']), ['english-a1']);
  });

  test('searches localized Arabic titles without case sensitivity', () {
    final result = filterCourseCatalogue(courses, query: 'بَايثون');
    expect(result, isEmpty);
    final plainResult = filterCourseCatalogue(courses, query: 'بايثون');
    expect(plainResult.map((course) => course['id']), ['python-basics']);
  });

  test('combines stage, academy and search filters', () {
    final result = filterCourseCatalogue(
      courses,
      stage: 'professional',
      academyId: 'languages',
      query: 'english',
    );
    expect(result.map((course) => course['id']), ['english-a1']);
  });

  test('returns all courses when filters are empty', () {
    expect(filterCourseCatalogue(courses), hasLength(3));
    expect(filterCourseCatalogue(courses, query: '   '), hasLength(3));
  });
}
