import 'package:academiyat_app/admin_course_review_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart' as academy;

void main() {
  group('isTerminalAuthRefreshFailure', () {
    test('only clears a session for an explicit unauthorized response', () {
      expect(academy.isTerminalAuthRefreshFailure(401), isTrue);
      expect(academy.isTerminalAuthRefreshFailure(400), isFalse);
      expect(academy.isTerminalAuthRefreshFailure(429), isFalse);
      expect(academy.isTerminalAuthRefreshFailure(500), isFalse);
      expect(academy.isTerminalAuthRefreshFailure(503), isFalse);
    });
  });

  group('isSafeAdminContentIdentifier', () {
    test('matches the backend identifier policy', () {
      expect(isSafeAdminContentIdentifier('course-2026_a'), isTrue);
      for (final value in [
        '',
        ' course-a',
        'course-a ',
        '../course',
        'course/a',
        'course.a',
        List.filled(81, 'a').join(),
      ]) {
        expect(isSafeAdminContentIdentifier(value), isFalse, reason: value);
      }
    });
  });

  group('isTerminalAdminRefreshFailure', () {
    test('only treats an invalid refresh token as a terminal session failure', () {
      expect(isTerminalAdminRefreshFailure(401), isTrue);
      expect(isTerminalAdminRefreshFailure(400), isFalse);
      expect(isTerminalAdminRefreshFailure(429), isFalse);
      expect(isTerminalAdminRefreshFailure(500), isFalse);
      expect(isTerminalAdminRefreshFailure(503), isFalse);
    });
  });

  group('adminLessonArabicPreview', () {
    test('prefers the existing Arabic block over an earlier English-only block', () {
      expect(
        adminLessonArabicPreview({
          'content': {
            'blocks': [
              {'type': 'text', 'text': {'en': 'English introduction'}},
              {'type': 'text', 'text': {'en': 'English body', 'ar': 'المحتوى العربي'}},
            ],
          },
        }),
        'المحتوى العربي',
      );
    });

    test('falls back to English when no Arabic text exists', () {
      expect(
        adminLessonArabicPreview({
          'content': {
            'blocks': [
              {'type': 'text', 'text': {'en': 'English lesson'}},
            ],
          },
        }),
        'English lesson',
      );
    });

    test('returns null when no readable text block exists', () {
      expect(adminLessonArabicPreview({'content': {'blocks': []}}), isNull);
    });
  });

  group('adminCourseReviewStatus', () {
    test('reads the canonical provenance field and honors explicit overrides', () {
      expect(
        adminCourseReviewStatus({
          'provenance': {'reviewStatus': 'approved'},
        }),
        'approved',
      );
      expect(
        adminCourseReviewStatus({
          'reviewStatus': 'needs_review',
          'provenance': {'reviewStatus': 'approved'},
        }),
        'needs_review',
      );
      expect(adminCourseReviewStatus({'status': 'draft'}), 'not_set');
      expect(adminCourseReviewStatus({}), 'not_set');
    });
  });

  group('isPendingAdminCourseReview', () {
    test('counts only items awaiting review and excludes rejected or approved items', () {
      expect(isPendingAdminCourseReview({'reviewStatus': 'needs_review'}), isTrue);
      expect(isPendingAdminCourseReview({'reviewStatus': 'in_review'}), isTrue);
      expect(isPendingAdminCourseReview({'reviewStatus': 'approved'}), isFalse);
      expect(isPendingAdminCourseReview({'reviewStatus': 'rejected'}), isFalse);
      expect(
        isPendingAdminCourseReview({
          'provenance': {'reviewStatus': 'needs_review'},
        }),
        isTrue,
      );
      expect(
        isPendingAdminCourseReview({
          'reviewStatus': 'approved',
          'provenance': {'reviewStatus': 'needs_review'},
        }),
        isFalse,
      );
      expect(isPendingAdminCourseReview({'status': 'draft'}), isFalse);
      expect(isPendingAdminCourseReview({'status': 'published'}), isFalse);
      expect(isPendingAdminCourseReview({}), isFalse);
    });
  });

  group('adminCourseSearchText', () {
    test('searches both locales, descriptions and academy names', () {
      final text = adminCourseSearchText(
        {
          'id': 'flutter',
          'academyId': 'programming',
          'title': {'ar': 'فلاتر', 'en': 'Flutter Development'},
          'description': {'ar': 'تطبيقات الهاتف', 'en': 'Mobile apps'},
        },
        academyTitle: 'أكاديمية البرمجة',
      );

      expect(text, contains('flutter development'));
      expect(text, contains('فلاتر'));
      expect(text, contains('mobile apps'));
      expect(text, contains('أكاديمية البرمجة'));
      expect(text, contains('programming'));
    });
  });

  group('parseAdminAcademyTitles', () {
    test('parses academy names and supports a missing legacy list', () {
      expect(parseAdminAcademyTitles(null), isEmpty);
      expect(
        parseAdminAcademyTitles([
          {'id': 'academy-1', 'title': {'ar': 'الأكاديمية الأولى', 'en': 'Academy One'}},
          {'id': 'academy-2', 'title': 'Academy Two'},
        ]),
        {'academy-1': 'الأكاديمية الأولى', 'academy-2': 'Academy Two'},
      );
    });

    test('rejects malformed academy lists and duplicate or blank IDs', () {
      expect(() => parseAdminAcademyTitles({}), throwsFormatException);
      expect(() => parseAdminAcademyTitles([null]), throwsFormatException);
      expect(() => parseAdminAcademyTitles([{'id': ' '}]), throwsFormatException);
      expect(() => parseAdminAcademyTitles([{'id': ' academy-1 '}]), throwsFormatException);
      expect(
        () => parseAdminAcademyTitles([{'id': 'same'}, {'id': 'same'}]),
        throwsFormatException,
      );
    });
  });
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

    test('deep-freezes nested catalogue and lesson JSON', () {
      final courses = parseAdminCourseCatalog({
        'courses': [
          {'id': 'course-1', 'title': {'ar': 'عنوان'}, 'tags': ['one']},
        ],
      });
      expect(
        () => (courses.single['title'] as Map)['ar'] = 'تغيير',
        throwsUnsupportedError,
      );
      expect(
        () => (courses.single['tags'] as List).add('two'),
        throwsUnsupportedError,
      );

      final lessons = parseAdminLevelLessons({
        'units': [
          {
            'title': {'ar': 'الوحدة'},
            'lessons': [
              {'id': 'lesson-1', 'content': {'blocks': [{'text': {'ar': 'نص'}}]}},
            ],
          },
        ],
      });
      expect(
        () => ((lessons.single['content'] as Map)['blocks'] as List).add({}),
        throwsUnsupportedError,
      );
      expect(
        () => (((lessons.single['content'] as Map)['blocks'] as List).first['text'] as Map)['ar'] = 'تغيير',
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
      expect(() => parseAdminCourseCatalog({'courses': [{'id': ' course-1 '}]}), throwsFormatException);
    });

    test('rejects unsafe academy identifiers in course records', () {
      expect(
        () => parseAdminCourseCatalog({
          'courses': [
            {'id': 'course-1', 'academyId': '../academy'},
          ],
        }),
        throwsFormatException,
      );
    });

    test('allows the same course identifier in different academies', () {
      final courses = parseAdminCourseCatalog({
        'courses': [
          {'id': 'intro', 'academyId': 'programming'},
          {'id': 'intro', 'academyId': 'languages'},
        ],
      });
      expect(courses, hasLength(2));
    });

    test('rejects duplicate course identifiers inside one academy', () {
      expect(
        () => parseAdminCourseCatalog({
          'courses': [
            {'id': 'intro', 'academyId': 'programming'},
            {'id': 'intro', 'academyId': 'programming'},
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
    test('rejects malformed level units and invalid lesson identifiers', () {
      expect(
        () => parseAdminLevelLessons({'units': [null]}),
        throwsFormatException,
      );
      expect(
        () => parseAdminLevelLessons({'units': [{'lessons': null}]}),
        throwsFormatException,
      );
      expect(
        () => parseAdminLevelLessons({'units': [{'lessons': [null]}]}),
        throwsFormatException,
      );
      expect(
        () => parseAdminLevelLessons({'units': [{'lessons': [{'id': '  '}]}]}),
        throwsFormatException,
      );
      expect(() => parseAdminLevelLessons({'units': [{'lessons': [{'id': ' lesson-1 '}]}]}), throwsFormatException);
      expect(() => parseAdminLevelLessons({'units': [{'lessons': [{'id': '../lesson'}]}]}), throwsFormatException);
      expect(() => parseAdminLevelLessons({'units': [{'lessons': [{'id': 'lesson/1'}]}]}), throwsFormatException);
    });

    test('builds a safe lesson revision while preserving media and quiz refs', () {
      final source = {
        'id': 'lesson-1',
        'title': {'en': 'Lesson', 'ar': 'قديم'},
        'content': {
          'blocks': [
            {'type': 'text', 'text': {'en': 'Old English', 'ar': 'قديم'}},
          ],
        },
        'media': {'videos': ['video-1'], 'pdfs': ['handout-1']},
        'assessmentRefs': ['quiz-1'],
        'reviewStatus': 'approved',
      };

      final revised = buildAdminLessonRevision(
        source,
        arabicTitle: 'عنوان جديد',
        arabicContent: 'شرح جديد',
      );

      expect(revised['id'], 'lesson-1');
      expect(revised['title'], {'en': 'Lesson', 'ar': 'عنوان جديد'});
      expect(
        ((revised['content'] as Map)['blocks'] as List).first['text'],
        {'en': 'Old English', 'ar': 'شرح جديد'},
      );
      expect(revised['media'], source['media']);
      expect(revised['assessmentRefs'], ['quiz-1']);
      expect(revised['reviewStatus'], 'needs_review');
      expect(source['reviewStatus'], 'approved');
    });

    test('updates the existing Arabic block after an English-only block', () {
      final revised = buildAdminLessonRevision(
        {
          'id': 'lesson-english-first',
          'content': {
            'blocks': [
              {'type': 'text', 'text': {'en': 'English only'}},
              {
                'type': 'text',
                'text': {'en': 'Existing English', 'ar': 'النص القديم'},
              },
            ],
          },
        },
        arabicTitle: 'عنوان محدث',
        arabicContent: 'محتوى محدث',
      );

      final blocks = (revised['content'] as Map)['blocks'] as List;
      expect(blocks[0]['text'], {'en': 'English only'});
      expect(
        blocks[1]['text'],
        {'en': 'Existing English', 'ar': 'محتوى محدث'},
      );
    });

    test('creates a text block for lessons without existing text', () {
      final revised = buildAdminLessonRevision(
        {'id': 'lesson-2', 'content': {'blocks': []}},
        arabicTitle: 'عنوان',
        arabicContent: 'نص',
      );
      expect(
        ((revised['content'] as Map)['blocks'] as List).single['text'],
        {'ar': 'نص'},
      );
    });

    test('rejects empty lesson revisions', () {
      expect(
        () => buildAdminLessonRevision(
          {'id': 'lesson-3'},
          arabicTitle: ' ',
          arabicContent: 'نص',
        ),
        throwsFormatException,
      );
    });

    test('flattens lessons from level units and rejects duplicate IDs', () {
      final lessons = parseAdminLevelLessons({
        'units': [
          {
            'title': {'ar': 'الوحدة الأولى'},
            'lessons': [
              {'id': 'lesson-1', 'title': {'ar': 'الدرس الأول'}},
              {'id': 'lesson-2', 'title': {'ar': 'الدرس الثاني'}},
            ],
          },
        ],
      });
      expect(lessons, hasLength(2));
      expect(lessons.first['_unitTitle'], {'ar': 'الوحدة الأولى'});
      expect(
        () => lessons.add({'id': 'lesson-3'}),
        throwsUnsupportedError,
      );
      expect(
        () => parseAdminLevelLessons({
          'units': [
            {'lessons': [{'id': 'same'}]},
            {'lessons': [{'id': 'same'}]},
          ],
        }),
        throwsFormatException,
      );
    });

  });
}
