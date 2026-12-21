/// Locale-aware readers for learner-facing content.
///
/// A localized map must never silently fall back to a language that the course
/// profile has hidden from learners.
String localizedValueForLocales(
  dynamic source,
  Iterable<String> locales, {
  String fallback = '',
}) {
  if (source is Map) {
    for (final locale in locales) {
      final key = locale.trim();
      if (key.isEmpty) continue;
      final value = source[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return fallback;
  }

  final value = source?.toString().trim() ?? '';
  return value.isEmpty ? fallback : value;
}

/// Returns only translations explicitly included in the learner's locale set.
List<MapEntry<String, String>> localizedEntriesForLocales(
  dynamic source,
  Iterable<String> locales,
) {
  if (source is! Map) {
    final value = source?.toString().trim() ?? '';
    if (value.isEmpty) return const [];
    final firstLocale = locales
        .map((locale) => locale.trim())
        .firstWhere((locale) => locale.isNotEmpty, orElse: () => 'und');
    return [MapEntry(firstLocale, value)];
  }

  final entries = <MapEntry<String, String>>[];
  final seen = <String>{};
  for (final locale in locales) {
    final key = locale.trim();
    if (key.isEmpty || !seen.add(key)) continue;
    final value = source[key]?.toString().trim() ?? '';
    if (value.isNotEmpty) entries.add(MapEntry(key, value));
  }
  return entries;
}
