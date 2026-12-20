/// Production Flutter entrypoint for Academiyat.
/// The structured application is composed from the role-specific screens in
/// lib/screens. The previous monolithic entrypoint contained duplicate class
/// and main() declarations; it is intentionally no longer compiled here.
import 'main_v2.dart' as structured;
import 'models/academy.dart';

export 'core/api_config.dart';
export 'models/academy.dart';
export 'models/catalogue.dart';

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
        .replaceAll(RegExp('[ً-ْٰـ]'), '')
        .replaceAll(RegExp('[إأآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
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

/// Validates the email format accepted by academy membership invitations.
bool isValidAcademyMemberEmail(String value) {
  final email = value.trim();
  if (email.isEmpty || email.length > 254 || email.contains(RegExp(r'\s'))) return false;
  final separator = email.lastIndexOf('@');
  if (separator <= 0 || separator != email.indexOf('@')) return false;
  final local = email.substring(0, separator);
  final domain = email.substring(separator + 1);
  if (local.length > 64 || local.startsWith('.') || local.endsWith('.') || local.contains('..')) return false;
  final labels = domain.split('.');
  if (labels.length < 2 || labels.any((label) => label.isEmpty || label.length > 63 || label.startsWith('-') || label.endsWith('-') || !RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(label))) return false;
  return RegExp(r"^[a-zA-Z0-9.!#$%&'*+/=?^_{}|~-]+$").hasMatch(local);
}

/// Retains a selected academy only while it remains in the refreshed catalogue.
String? resolveSelectedAcademyId(List<Academy> academies, String? selectedId) {
  if (selectedId == null) return null;
  return academies.any((academy) => academy.id == selectedId) ? selectedId : null;
}

/// Calculates progress weighted by the number of lessons tracked per course.
double calculateWeightedLearningProgress(List<Map<String, dynamic>> courseProgress) {
  var trackedLessons = 0.0;
  var weightedProgress = 0.0;
  for (final course in courseProgress) {
    final count = (course['trackedLessons'] as num?)?.toDouble() ?? 0;
    final progress = (course['averageProgressPercent'] as num?)?.toDouble() ?? 0;
    if (count <= 0) continue;
    trackedLessons += count;
    weightedProgress += count * progress.clamp(0.0, 100.0).toDouble();
  }
  if (trackedLessons == 0) return 0;
  return weightedProgress / trackedLessons;
}
