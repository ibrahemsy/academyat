import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/academy_course.dart';
import '../models/education_stage.dart';

class CourseCatalogRepository {
  const CourseCatalogRepository();

  static const assetPath = 'content/catalog/courses-index.json';

  Future<List<AcademyCourse>> loadCourses() async {
    final source = await rootBundle.loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Course catalogue root must be an object.');
    }
    final rawCourses = decoded['courses'];
    if (rawCourses is! List) {
      throw const FormatException('Course catalogue must contain a courses list.');
    }
    return rawCourses
        .whereType<Map>()
        .map((item) => AcademyCourse.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .where((course) => course.id.isNotEmpty)
        .toList(growable: false);
  }
  
  Future<List<EducationStage>> loadStages() async {
    const path = 'content/catalog/academic-taxonomy.json';
    final source = await rootBundle.loadString(path);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> || decoded['stages'] is! List) {
      throw const FormatException('Academic taxonomy must contain a stages list.');
    }
    return (decoded['stages'] as List)
        .whereType<Map>()
        .map((item) => EducationStage.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ))
        .where((stage) => stage.id.isNotEmpty)
        .toList(growable: false);
  }
}
