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

  test('searches Arabic and English localized titles', () {
    final arabicResult = filterCourseCatalogue(courses, query: 'بايثون');
    expect(arabicResult.map((course) => course['id']), ['python-basics']);
    final englishResult = filterCourseCatalogue(courses, query: 'English');
    expect(englishResult.map((course) => course['id']), ['english-a1']);
  });

  test('normalizes Arabic diacritics and alef variants while searching', () {
    final result = filterCourseCatalogue(
      courses,
      query: 'إِنْجِلِيزِيَّة',
    );
    expect(result.map((course) => course['id']), ['english-a1']);
  });

  test('normalizes Arabic ya variants and case in multilingual searches', () {
    final result = filterCourseCatalogue(
      courses,
      query: 'PYTHON',
    );
    expect(result.map((course) => course['id']), ['python-basics']);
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


  test('normalizes repeated whitespace in multilingual catalogue queries', () {
    final result = filterCourseCatalogue(
      courses,
      query: '  PYTHON   BASICS  ',
    );
    expect(result.map((course) => course['id']), ['python-basics']);
  });

  test('matches all search terms regardless of their order', () {
    final result = filterCourseCatalogue(
      courses,
      query: 'BASICS   PYTHON',
    );
    expect(result.map((course) => course['id']), ['python-basics']);

    final incomplete = filterCourseCatalogue(
      courses,
      query: 'PYTHON ADVANCED',
    );
    expect(incomplete, isEmpty);
  });

  test('returns all courses when filters are empty', () {
    expect(filterCourseCatalogue(courses), hasLength(3));
    expect(filterCourseCatalogue(courses, query: '   '), hasLength(3));
  });
}
