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

    test('falls back to any available translation when configured locales are missing', () {
      expect(
        localizedCourseValue({'de': 'Deutsch'}, ['ar', 'tr'], fallback: '—'),
        'Deutsch',
      );
    });

    test('uses the fallback for empty or missing values', () {
      expect(localizedCourseValue({'ar': '  '}, ['ar'], fallback: 'Untitled'), 'Untitled');
      expect(localizedCourseValue(null, ['ar'], fallback: 'Untitled'), 'Untitled');
    });
  });
}
