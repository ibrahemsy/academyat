/// Resolves the ordered locale set that a learner should see for a course.
///
/// The explicit visibleLanguages list takes precedence. If it is omitted, the
/// list is composed from instruction, target and (optionally) bridge locales.
/// Legacy courses fall back to Arabic, Turkish and English.
List<String> courseVisibleLocales(Map<String, dynamic> course) {
  final profile = course['learningProfile'];
  if (profile is! Map) return const ['ar', 'tr', 'en'];

  List<String> readLocales(String key) {
    final value = profile[key];
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((locale) => locale.trim())
        .where((locale) => locale.isNotEmpty)
        .toList();
  }

  final bridgeLocales = readLocales('bridgeLocales').toSet();
  final configuredVisible = readLocales('visibleLanguages');
  final visible = configuredVisible.isNotEmpty
      ? configuredVisible
      : <String>[
          ...readLocales('instructionLocales'),
          ...readLocales('targetLocales'),
          if (profile['showBridgeLanguage'] != false)
            ...readLocales('bridgeLocales'),
        ];

  final filtered = visible
      .where((locale) =>
          profile['showBridgeLanguage'] != false || !bridgeLocales.contains(locale))
      .toSet()
      .toList(growable: false);
  return filtered.isEmpty ? const ['ar', 'tr', 'en'] : filtered;
}

/// Picks the first non-empty translation matching [locales], then any
/// available translation, and finally [fallback].
String localizedCourseValue(
  dynamic value,
  List<String> locales, {
  String fallback = '',
}) {
  if (value is Map) {
    for (final locale in locales) {
      final text = value[locale]?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    for (final candidate in value.values) {
      final text = candidate?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}
