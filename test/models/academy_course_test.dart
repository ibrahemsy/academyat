import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat/models/academy_course.dart';

void main() {
  group('AcademyCourse', () {
    test('prefers the requested language and falls back to the other', () {
      final course = AcademyCourse.fromJson({
        'id': 'english_a1',
        'title': {'ar': '', 'en': 'English A1'},
        'description': {'ar': 'اللغة الإنجليزية للمبتدئين', 'en': ''},
        'status': 'draft',
      });

      expect(course.titleFor(true), 'English A1');
      expect(course.titleFor(false), 'English A1');
      expect(course.descriptionFor(true), 'اللغة الإنجليزية للمبتدئين');
      expect(course.descriptionFor(false), 'اللغة الإنجليزية للمبتدئين');
    });

    test('identifies published courses without exposing drafts as published', () {
      final published = AcademyCourse.fromJson({
        'id': 'published_course',
        'title': {'ar': 'دورة منشورة'},
        'status': 'published',
      });
      final draft = AcademyCourse.fromJson({
        'id': 'draft_course',
        'title': {'ar': 'دورة مسودة'},
      });

      expect(published.isPublished, isTrue);
      expect(published.statusLabel(true), 'منشورة');
      expect(draft.isPublished, isFalse);
      expect(draft.statusLabel(true), 'مسودة');
    });
  });
}
