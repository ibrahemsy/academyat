import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat/data/course_catalog_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads a non-empty catalogue with unique course identifiers', () async {
    const repository = CourseCatalogRepository();
    final courses = await repository.loadCourses();
    final ids = courses.map((course) => course.id).toSet();

    expect(courses, isNotEmpty);
    expect(ids.length, courses.length);
  });

  test('loads all configured education stages and their tracks', () async {
    const repository = CourseCatalogRepository();
    final stages = await repository.loadStages();

    expect(stages.map((stage) => stage.id), containsAll(['basic', 'secondary', 'university', 'professional']));
    expect(stages.every((stage) => stage.tracks.isNotEmpty), isTrue);
  });
}
