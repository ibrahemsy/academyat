List<Map<String, dynamic>> filterCourseCatalogue(
  Iterable<Map<String, dynamic>> courses, {
  String? academyId,
  String? stage,
  String? query,
}) {
  final normalizedQuery = (query ?? '').trim().toLowerCase();
  return courses.where((course) {
    if (academyId != null && academyId.isNotEmpty &&
        course['academyId']?.toString() != academyId) {
      return false;
    }
    if (stage != null && stage.isNotEmpty &&
        course['stage']?.toString() != stage) {
      return false;
    }
    if (normalizedQuery.isEmpty) return true;

    final searchableValues = <String>[
      course['id']?.toString() ?? '',
      course['academyId']?.toString() ?? '',
      _localizedCatalogueText(course['title']),
      _localizedCatalogueText(course['description']),
    ];
    return searchableValues.any(
      (value) => value.toLowerCase().contains(normalizedQuery),
    );
  }).toList(growable: false);
}

String _localizedCatalogueText(dynamic value) {
  if (value is Map) {
    return value.values.map((item) => item?.toString() ?? '').join(' ');
  }
  return value?.toString() ?? '';
}
