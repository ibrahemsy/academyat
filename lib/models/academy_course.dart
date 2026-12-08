class AcademyCourse {
  const AcademyCourse({
    required this.id,
    required this.academyId,
    required this.title,
    required this.description,
    required this.path,
    required this.status,
    required this.visibility,
    required this.stage,
    required this.reviewStatus,
  });

  final String id;
  final String academyId;
  final Map<String, dynamic> title;
  final Map<String, dynamic> description;
  final String path;
  final String status;
  final String visibility;
  final String stage;
  final String reviewStatus;

  factory AcademyCourse.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> localized(Object? value) {
      if (value is Map<String, dynamic>) return value;
      if (value is Map) return value.map((key, value) => MapEntry(key.toString(), value));
      return const <String, dynamic>{};
    }

    String text(String key, {String fallback = ''}) {
      final value = json[key];
      return value is String && value.trim().isNotEmpty ? value : fallback;
    }

    return AcademyCourse(
      id: text('id'),
      academyId: text('academyId'),
      title: localized(json['title']),
      description: localized(json['description']),
      path: text('path'),
      status: text('status', fallback: 'draft'),
      visibility: text('visibility', fallback: 'private'),
      stage: text('stage', fallback: 'professional'),
      reviewStatus: text('reviewStatus', fallback: 'needs_review'),
    );
  }

  String titleFor(bool arabic) => _localized(title, arabic, id);
  String descriptionFor(bool arabic) => _localized(description, arabic, '');

  String _localized(Map<String, dynamic> values, bool arabic, String fallback) {
    final primary = values[arabic ? 'ar' : 'en'];
    if (primary is String && primary.trim().isNotEmpty) return primary;
    final secondary = values[arabic ? 'en' : 'ar'];
    if (secondary is String && secondary.trim().isNotEmpty) return secondary;
    return fallback;
  }

  bool get isPublished => status.toLowerCase() == 'published';

  String statusLabel(bool arabic) {
    switch (status.toLowerCase()) {
      case 'published':
        return arabic ? 'منشورة' : 'Published';
      case 'in_review':
        return arabic ? 'قيد المراجعة' : 'In review';
      case 'archived':
        return arabic ? 'مؤرشفة' : 'Archived';
      default:
        return arabic ? 'مسودة' : 'Draft';
    }
  }
}
