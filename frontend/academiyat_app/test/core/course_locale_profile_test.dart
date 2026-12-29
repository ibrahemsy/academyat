import 'package:academiyat_app/core/course_locale_profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('courseVisibleLocales', () {
    test('honors the configured visible language order', () {
      expect(
        courseVisibleLocales({
          'learningProfile': {
            'instructionLocales': ['ar'],
            'targetLocales': ['tr'],
            'bridgeLocales': ['en'],
            'visibleLanguages': ['tr', 'ar', 'en'],
            'showBridgeLanguage': true,
          },
        }),
        ['tr', 'ar', 'en'],
      );
    });

    test('removes bridge locales when bridge display is disabled', () {
      expect(
        courseVisibleLocales({
          'learningProfile': {
            'instructionLocales': ['ar'],
            'targetLocales': ['tr'],
            'bridgeLocales': ['en'],
            'visibleLanguages': ['ar', 'tr', 'en'],
            'showBridgeLanguage': false,
          },
        }),
        ['ar', 'tr'],
      );
    });

    test('builds visible languages when an explicit list is absent', () {
      expect(
        courseVisibleLocales({
          'learningProfile': {
            'instructionLocales': ['ar'],
            'targetLocales': ['tr'],
            'bridgeLocales': ['en'],
            'showBridgeLanguage': true,
          },
        }),
        ['ar', 'tr', 'en'],
      );
    });

    test('removes duplicate and blank locale identifiers', () {
      expect(
        courseVisibleLocales({
          'learningProfile': {
            'instructionLocales': [' ar ', 'ar', ''],
            'targetLocales': ['tr', 'tr'],
            'visibleLanguages': ['tr', 'ar', 'tr', ' '],
          },
        }),
        ['tr', 'ar'],
      );
    });


    test('does not restore default locales when all configured locales are hidden',
        () {
      expect(
        courseVisibleLocales({
          'learningProfile': {
            'visibleLanguages': ['en'],
            'bridgeLocales': ['en'],
            'showBridgeLanguage': false,
          },
        }),
        isEmpty,
      );
    });

    test('uses compatibility defaults for legacy courses without a profile', () {
      expect(courseVisibleLocales({'id': 'legacy-course'}), ['ar', 'tr', 'en']);
    });
  });

  group('localizedCourseValue', () {
    test('uses the first available translation from the configured order', () {
      expect(
        localizedCourseValue(
          {'ar': 'تعلم التركية', 'tr': 'Türkçe Öğren', 'en': 'Learn Turkish'},
          ['tr', 'en'],
        ),
        'Türkçe Öğren',
      );
    });

    test('does not fall back to a translation in a hidden locale', () {
      expect(
        localizedCourseValue({'de': 'Deutsch'}, ['ar', 'tr'], fallback: '—'),
        '—',
      );
    });

    test('matches BCP-47 locale identifiers case-insensitively', () {
      expect(
        localizedCourseValue(
          {'pt-br': 'Curso em português brasileiro'},
          ['PT-BR'],
        ),
        'Curso em português brasileiro',
      );
      expect(
        localizedCourseEntries(
          {'zh-hans-cn': '简体中文'},
          ['ZH-Hans-CN'],
        ).map((entry) => [entry.key, entry.value]).toList(),
        [
          ['ZH-Hans-CN', '简体中文'],
        ],
      );
    });

    test('keeps plain non-localized strings available', () {
      expect(localizedCourseValue('Course overview', ['tr']), 'Course overview');
    });

    test('returns only configured learner-visible translations', () {
      expect(
        localizedCourseEntries(
          {'ar': 'مرحبا', 'tr': 'Merhaba', 'en': 'Hello'},
          ['tr', 'ar'],
        ).map((entry) => [entry.key, entry.value]).toList(),
        [
          ['tr', 'Merhaba'],
          ['ar', 'مرحبا'],
        ],
      );
      expect(
        localizedCourseEntries({'ar': 'مرحبا', 'en': 'Hello'}, ['tr']),
        isEmpty,
      );
    });

    test('uses the fallback for empty or missing values', () {
      expect(localizedCourseValue({'ar': '  '}, ['ar'], fallback: 'Untitled'), 'Untitled');
      expect(localizedCourseValue(null, ['ar'], fallback: 'Untitled'), 'Untitled');
    });
  });
}
