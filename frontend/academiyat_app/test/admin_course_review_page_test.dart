import 'package:academiyat_app/admin_course_review_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseAdminCourseCatalog', () {
    test('parses a valid catalogue and returns immutable results', () {
      final courses = parseAdminCourseCatalog({
        'academies': [
          {'id': 'programming'},
        ],
        'courses': [
          {'id': 'flutter', 'academyId': 'programming'},
        ],
      });

      expect(courses, hasLength(1));
      expect(courses.single['id'], 'flutter');
      expect(
        () => courses.add({'id': 'another'}),
        throwsUnsupportedError,
      );
      expect(
        () => courses.single['id'] = 'changed',
        throwsUnsupportedError,
      );
    });

    test('rejects a missing or non-array courses collection', () {
      expect(
        () => parseAdminCourseCatalog({'academies': []}),
        throwsFormatException,
      );
      expect(
        () => parseAdminCourseCatalog({'courses': {}}),
        throwsFormatException,
      );
    });

    test('rejects malformed records and blank identifiers', () {
      expect(
        () => parseAdminCourseCatalog({'courses': [null]}),
        throwsFormatException,
      );
      expect(
        () => parseAdminCourseCatalog({
          'courses': [
            {'id': '  '},
          ],
        }),
        throwsFormatException,
      );
    });

    test('rejects duplicate course identifiers', () {
      expect(
        () => parseAdminCourseCatalog({
          'courses': [
            {'id': 'same'},
            {'id': 'same'},
          ],
        }),
        throwsFormatException,
      );
    });
  });
}
