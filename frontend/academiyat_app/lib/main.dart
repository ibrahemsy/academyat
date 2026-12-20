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
    final rawCount = course['trackedLessons'];
    final rawProgress = course['averageProgressPercent'];
    if (rawCount is! num || rawProgress is! num ||
        !rawCount.isFinite || !rawProgress.isFinite ||
        rawCount <= 0 || rawCount > 1000000 ||
        rawCount % 1 != 0) {
      continue;
    }
    final count = rawCount.toDouble();
    trackedLessons += count;
    weightedProgress += count * rawProgress.clamp(0.0, 100.0).toDouble();
  }
  if (trackedLessons == 0) return 0;
  return weightedProgress / trackedLessons;
}

/// Finds an active enrollment only when both academy and course identities match.
String? findActiveEnrollmentId(
  List<Map<String, dynamic>> enrollments, {
  required String academyId,
  required String courseId,
}) {
  final academy = academyId.trim();
  final course = courseId.trim();
  if (academy.isEmpty || course.isEmpty) return null;
  for (final enrollment in enrollments) {
    if (enrollment['academyId'] != academy ||
        enrollment['courseId'] != course ||
        enrollment['status'] != 'active') {
      continue;
    }
    final id = enrollment['enrollmentId'];
    if (id is String && id.trim().isNotEmpty) return id;
  }
  return null;
}

/// Returns true only for an explicitly free course with a zero payable amount.
bool isExplicitlyFreeCoursePricing(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  if (pricing is! Map || pricing['isFree'] != true) return false;
  final amount = pricing['amountMinor'];
  final discount = pricing['discountMinor'] ?? 0;
  return amount is int && amount == 0 && discount is int && discount == 0;
}

/// Validates integer minor-unit pricing without unsafe Web integer conversion.
bool hasValidPaidCoursePricing(Map<String, dynamic> course) {
  final pricing = course['pricing'];
  if (pricing is! Map || pricing['isFree'] != false) return false;
  final currency = pricing['currencyCode'];
  final amount = pricing['amountMinor'];
  final discount = pricing['discountMinor'] ?? 0;
  const maxSafeInteger = 9007199254740991;
  if (currency is! String ||
      !RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
      amount is! int ||
      amount <= 0 ||
      amount > maxSafeInteger ||
      discount is! int ||
      discount < 0 ||
      discount >= amount ||
      discount > maxSafeInteger) {
    return false;
  }
  return true;
}

/// Validates a media stream URL against the configured API origin and route.
Uri validateMediaStreamUri({
  required String apiUrl,
  required String streamUrl,
  bool requireHttps = false,
}) {
  final api = Uri.tryParse(apiUrl.trim());
  final stream = Uri.tryParse(streamUrl.trim());
  bool validOrigin(Uri? uri) =>
      uri != null &&
      uri.hasScheme &&
      uri.host.isNotEmpty &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.userInfo.isEmpty &&
      uri.hasAuthority;
  if (!validOrigin(api) || !validOrigin(stream)) {
    throw const FormatException('عنوان بث الوسائط غير صالح.');
  }
  if (requireHttps && (api!.scheme != 'https' || stream!.scheme != 'https')) {
    throw const FormatException('يتطلب بث الوسائط اتصال HTTPS.');
  }
  if (api!.scheme != stream!.scheme ||
      api.host.toLowerCase() != stream.host.toLowerCase() ||
      api.port != stream.port ||
      stream.userInfo.isNotEmpty ||
      stream.hasFragment) {
    throw const FormatException('يجب أن يكون رابط البث من أصل واجهة API نفسه.');
  }
  final route = RegExp(
    r'^/api/v1/media/[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}/stream$',
  );
  if (!route.hasMatch(stream.path)) {
    throw const FormatException('مسار بث الوسائط غير مسموح.');
  }
  final tokens = stream.queryParametersAll;
  if (tokens.isNotEmpty &&
      (tokens.length != 1 ||
       !tokens.containsKey('token') ||
       tokens['token']!.length != 1 ||
       tokens['token']!.single.trim().isEmpty)) {
    throw const FormatException('معاملات رابط بث الوسائط غير مسموحة.');
  }
  return stream;
}
