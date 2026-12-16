import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import '../models/catalogue.dart';
import 'catalogue_cache.dart';

class CatalogueService {
  CatalogueService({this.baseUrl, CatalogueCache? cache})
      : _cache = cache ?? CatalogueCache();

  final String? baseUrl;
  final CatalogueCache _cache;

  String get _base => baseUrl ?? apiBaseUrl;

  /// Loads catalogue from network; on failure returns last offline snapshot if any.
  Future<Catalogue> load({bool allowCacheFallback = true}) async {
    try {
      final response = await http
          .get(Uri.parse('$_base/api/v1/catalog/courses'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
      }
      final catalogue = Catalogue.fromJson(Map<String, dynamic>.from(decoded));
      await _cache.save(catalogue);
      return catalogue;
    } catch (e) {
      if (allowCacheFallback) {
        final cached = await _cache.read();
        if (cached != null) return cached;
      }
      rethrow;
    }
  }
}
