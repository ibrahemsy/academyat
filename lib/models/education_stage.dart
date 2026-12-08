class EducationStage {
  const EducationStage({
    required this.id,
    required this.title,
    required this.tracks,
  });

  final String id;
  final Map<String, dynamic> title;
  final List<String> tracks;

  factory EducationStage.fromJson(Map<String, dynamic> json) {
    final rawTitle = json['title'];
    final title = rawTitle is Map
        ? rawTitle.map((key, value) => MapEntry(key.toString(), value))
        : <String, dynamic>{};
    final rawTracks = json['tracks'];
    return EducationStage(
      id: json['id'] is String ? json['id'] as String : '',
      title: title,
      tracks: rawTracks is List
          ? rawTracks.whereType<String>().toList(growable: false)
          : const [],
    );
  }

  String titleFor(bool arabic) {
    final preferred = title[arabic ? 'ar' : 'en'];
    if (preferred is String && preferred.isNotEmpty) return preferred;
    final fallback = title[arabic ? 'en' : 'ar'];
    return fallback is String ? fallback : id;
  }
}
