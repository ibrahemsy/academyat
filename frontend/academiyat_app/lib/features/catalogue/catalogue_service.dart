import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/catalogue_models.dart';

class CatalogueService {
  CatalogueService({required this.apiBaseUrl, http.Client? client})
      : _client = client;

  final String apiBaseUrl;
  final http.Client? _client;

  Future<Catalogue> load() async {
    final uri = Uri.parse('$apiBaseUrl/api/v1/catalog/courses');
    final response = await (_client == null ? http.get(uri) : _client.get(uri))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
    }
    return Catalogue.fromJson(decoded);
  }
}
