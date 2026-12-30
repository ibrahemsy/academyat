/// Resolves the ordered locale set that a learner should see for a course.
///
/// The explicit visibleLanguages list takes precedence. If it is omitted, the
/// list is composed from instruction, target and (optionally) bridge locales.
/// Locale identifiers are matched case-insensitively, as BCP-47 tags are.
/// Legacy courses fall back to Arabic, Turkish and English.
String _localeLookupKey(String locale) => locale.trim().toLowerCase();

dynamic _localizedMapValue(Map value, String locale) {
  final exact = value[locale];
  if (exact != null && exact.toString().trim().isNotEmpty) return exact;

  final wanted = _localeLookupKey(locale);
  for (final entry in value.entries) {
    if (_localeLookupKey(entry.key.toString()) == wanted &&
        entry.value != null &&
        entry.value.toString().trim().isNotEmpty) {
      return entry.value;
    }
  }
  return null;
}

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

  final bridgeLocales = readLocales('bridgeLocales')
      .map(_localeLookupKey)
      .toSet();
  final configuredVisible = readLocales('visibleLanguages');
  final instructionLocales = readLocales('instructionLocales');
  final targetLocales = readLocales('targetLocales');
  final visible = configuredVisible.isNotEmpty
      ? configuredVisible
      : <String>[
          ...instructionLocales,
          ...targetLocales,
          if (profile['showBridgeLanguage'] != false)
            ...readLocales('bridgeLocales'),
        ];

  final seenLocales = <String>{};
  final filtered = visible.where((locale) {
    final key = _localeLookupKey(locale);
    if (key.isEmpty ||
        (profile['showBridgeLanguage'] == false &&
            bridgeLocales.contains(key))) {
      return false;
    }
    return seenLocales.add(key);
  }).toList(growable: false);
  final hasLanguageConfiguration = configuredVisible.isNotEmpty ||
      instructionLocales.isNotEmpty ||
      targetLocales.isNotEmpty ||
      bridgeLocales.isNotEmpty;
  if (filtered.isEmpty && !hasLanguageConfiguration) {
    return const ['ar', 'tr', 'en'];
  }
  return filtered;
}

/// Picks the first non-empty translation matching [locales], then [fallback].
/// Translations outside the learner-visible locale list are never exposed.
String localizedCourseValue(
  dynamic value,
  List<String> locales, {
  String fallback = '',
}) {
  if (value is Map) {
    for (final locale in locales) {
      final text = _localizedMapValue(value, locale)?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return fallback;
  }

  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

/// Returns localized entries in the learner-visible locale order only.
List<MapEntry<String, String>> localizedCourseEntries(
  dynamic value,
  List<String> locales,
) {
  if (value is! Map) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return const [];
    final locale = locales.map((item) => item.trim()).firstWhere(
          (item) => item.isNotEmpty,
          orElse: () => 'und',
        );
    return [MapEntry(locale, text)];
  }

  final entries = <MapEntry<String, String>>[];
  final seen = <String>{};
  for (final locale in locales) {
    final key = locale.trim();
    final lookupKey = _localeLookupKey(key);
    if (lookupKey.isEmpty || !seen.add(lookupKey)) continue;
    final text = _localizedMapValue(value, key)?.toString().trim() ?? '';
    if (text.isNotEmpty) entries.add(MapEntry(key, text));
  }
  return entries;
}
