import 'package:academiyat_app/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AcademiyatTheme', () {
    test('light theme uses the shared Material 3 education palette', () {
      final theme = AcademiyatTheme.light;

      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, isNot(Colors.transparent));
      expect(theme.inputDecorationTheme.filled, isTrue);
      expect(theme.filledButtonTheme.style, isNotNull);
      expect(theme.outlinedButtonTheme.style, isNotNull);
    });

    test('dark theme preserves Material 3 components and dark surfaces', () {
      final theme = AcademiyatTheme.dark;

      expect(theme.useMaterial3, isTrue);
      expect(theme.brightness, Brightness.dark);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF101820));
      expect(theme.inputDecorationTheme.filled, isTrue);
    });
  });
}
