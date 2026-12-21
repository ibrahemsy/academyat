import 'package:academiyat_app/core/localized_content.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('localized map returns the first available visible language', () {
    expect(
      localizedValueForLocales(
        {'ar': 'مرحبا', 'tr': 'Merhaba', 'en': 'Hello'},
        const ['tr', 'en'],
      ),
      'Merhaba',
    );
  });

  test('localized map never falls back to a hidden language', () {
    expect(
      localizedValueForLocales(
        {'ar': 'مرحبا', 'en': 'Hello'},
        const ['tr'],
        fallback: 'course-1',
      ),
      'course-1',
    );
  });

  test('localized entries include only configured visible languages', () {
    expect(
      localizedEntriesForLocales(
        {'ar': 'مرحبا', 'tr': 'Merhaba', 'en': 'Hello', 'fr': 'Bonjour'},
        const ['ar', 'tr'],
      ),
      [const MapEntry('ar', 'مرحبا'), const MapEntry('tr', 'Merhaba')],
    );
  });

  test('localized entries are empty when no visible translation exists', () {
    expect(
      localizedEntriesForLocales(
        {'ar': 'مرحبا', 'en': 'Hello'},
        const ['tr'],
      ),
      isEmpty,
    );
  });

  test('plain unlocalized strings remain available as generic content', () {
    expect(
      localizedValueForLocales('Course overview', const ['tr']),
      'Course overview',
    );
    expect(
      localizedEntriesForLocales('Course overview', const ['tr']),
      [const MapEntry('tr', 'Course overview')],
    );
  });
}
