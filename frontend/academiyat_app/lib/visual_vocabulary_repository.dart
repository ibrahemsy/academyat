import 'dart:convert';
import 'package:flutter/services.dart';
import 'student_language_profile.dart';

class VisualVocabularyItem {
  const VisualVocabularyItem({required this.code, required this.file,
    required this.status, required this.meanings, this.difficulty = 1});
  final String code, file, status;
  final int difficulty;
  final Map<String, String> meanings;

  factory VisualVocabularyItem.fromJson(Map<String, dynamic> json) {
    final raw = json['meanings'];
    if (raw is! Map) throw const FormatException('معاني المفردة غير صالحة');
    return VisualVocabularyItem(
      code: json['code'] as String, file: json['file'] as String,
      status: json['status'] as String? ?? 'pending',
      difficulty: (json['difficulty'] as num?)?.toInt() ?? 1,
      meanings: Map<String, String>.from(raw),
    );
  }

  Map<String, String> meaningsFor(StudentLanguageProfile profile) =>
      profile.visibleTranslations(meanings).cast<String, String>();
}

class VisualVocabularyCategory {
  const VisualVocabularyCategory({required this.id, required this.names,
    required this.items, required this.imageFormat});
  final String id, imageFormat;
  final Map<String, String> names;
  final List<VisualVocabularyItem> items;

  factory VisualVocabularyCategory.fromJson(Map<String, dynamic> json) {
    final meta = Map<String, dynamic>.from(json['meta'] as Map);
    final names = Map<String, dynamic>.from(json['category_name'] as Map);
    final ids = <String>{};
    final items = (json['items'] as List).map((raw) {
      final item = VisualVocabularyItem.fromJson(Map<String, dynamic>.from(raw as Map));
      if (!RegExp(r'^[a-z0-9]{6,16}$').hasMatch(item.code) || !ids.add(item.code)) {
        throw FormatException('كود مفردة غير صالح أو مكرر: ${item.code}');
      }
      if (item.file.isEmpty || item.file.startsWith('/') || item.file.contains('..')) {
        throw FormatException('مسار صورة غير آمن للمفردة ${item.code}');
      }
      return item;
    }).toList(growable: false);
    return VisualVocabularyCategory(
      id: meta['category'] as String,
      names: names.map<String, String>((key, value) => MapEntry(key.toString(), value.toString())),
      items: List.unmodifiable(items),
      imageFormat: meta['image_format'] as String? ?? 'webp',
    );
  }

  List<VisualVocabularyItem> forProfile(StudentLanguageProfile profile) =>
      items.where((item) => profile.visibleLanguages.every(item.meanings.containsKey)).toList();
}

class VisualVocabularyRepository {
  const VisualVocabularyRepository();
  Future<VisualVocabularyCategory> loadCategory(String assetPath) async {
    final decoded = jsonDecode(await rootBundle.loadString(assetPath));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('صيغة ملف مكتبة المفردات غير صحيحة');
    }
    return VisualVocabularyCategory.fromJson(decoded);
  }
}
