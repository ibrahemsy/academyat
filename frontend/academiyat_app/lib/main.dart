/// Production Flutter entrypoint for Academiyat.
/// The structured application is composed from the role-specific screens in
/// lib/screens. The previous monolithic entrypoint contained duplicate class
/// and main() declarations; it is intentionally no longer compiled here.
import 'main_v2.dart' as structured;

void main() => structured.main();

double lessonPlaybackPercent(
  Duration position,
  Duration duration, {
  bool completed = false,
}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  final ratio = position.inMicroseconds / duration.inMicroseconds;
  return (ratio * 100).clamp(0.0, 99.9).toDouble();
}

/// Filters localized course catalogue entries using Arabic-aware normalization.
List<Map<String, dynamic>> filterCourseCatalogue(
  List<Map<String, dynamic>> courses, {
  String? stage,
  String? academyId,
  String query = '',
}) {
  String normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[\\u064B-\\u065F\\u0670\\u0640]'), '')
        .replaceAll(RegExp('[إأآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\\s+'), ' ')
        .trim();
  }

  final terms = normalize(query).split(' ').where((term) => term.isNotEmpty).toList();
  return courses.where((course) {
    if (stage != null && course['stage']?.toString() != stage) return false;
    if (academyId != null && course['academyId']?.toString() != academyId) return false;
    if (terms.isEmpty) return true;

    String localized(Object? value) {
      if (value is Map) {
        return [value['ar'], value['en'], ...value.values]
            .whereType<Object>()
            .map((item) => item.toString())
            .join(' ');
      }
      return value?.toString() ?? '';
    }

    final searchable = normalize([
      course['id']?.toString() ?? '',
      localized(course['title']),
      localized(course['description']),
    ].join(' '));
    return terms.every(searchable.contains);
  }).toList();
}
