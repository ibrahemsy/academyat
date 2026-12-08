class Academy {
  const Academy({required this.id, required this.title, required this.stage});

  final String id;
  final Map<String, dynamic> title;
  final String stage;

  factory Academy.fromJson(Map<String, dynamic> json) => Academy(
        id: json['id'] as String,
        title: Map<String, dynamic>.from(json['title'] as Map? ?? const {}),
        stage: json['stage'] as String? ?? 'professional',
      );

  String get arabicTitle => title['ar'] as String? ?? id;
}

class Catalogue {
  const Catalogue({required this.academies, required this.courses});

  final List<Academy> academies;
  final List<Map<String, dynamic>> courses;

  factory Catalogue.fromJson(Map<String, dynamic> json) => Catalogue(
        academies: (json['academies'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Academy.fromJson(Map<String, dynamic>.from(item)))
            .toList(),
        courses: (json['courses'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(),
      );
}

String _allLocalizedText(Object? value) {
  if (value is Map) return value.values.whereType<String>().join(' ');
  return value?.toString() ?? '';
}

List<Map<String, dynamic>> filterCourseCatalogue(
  Iterable<Map<String, dynamic>> courses, {
  String? stage,
  String? academyId,
  String query = '',
}) {
  final normalizedQuery = query.trim().toLowerCase();
  return courses.where((course) {
    if (stage != null && course['stage'] != stage) return false;
    if (academyId != null && course['academyId'] != academyId) return false;
    if (normalizedQuery.isEmpty) return true;
    final searchable = <String>[
      _allLocalizedText(course['title']),
      _allLocalizedText(course['description']),
      course['id']?.toString() ?? '',
      course['academyId']?.toString() ?? '',
    ].join(' ').toLowerCase();
    return searchable.contains(normalizedQuery);
  }).toList();
}
