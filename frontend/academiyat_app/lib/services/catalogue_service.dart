import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import '../models/catalogue.dart';
import 'catalogue_cache.dart';

class CatalogueService {
  CatalogueService({this.baseUrl, CatalogueCache? cache, http.Client? client})
      : _cache = cache ?? CatalogueCache(),
        _client = client;

  final String? baseUrl;
  final CatalogueCache _cache;
  final http.Client? _client;

  String get _base => baseUrl ?? apiBaseUrl;

  /// Loads catalogue from network; on failure returns last offline snapshot if any.
  Future<Catalogue> load({bool allowCacheFallback = true}) async {
    try {
      final request = _client?.get(Uri.parse('$_base/api/v1/catalog/courses')) ??
          http.get(Uri.parse('$_base/api/v1/catalog/courses'));
      final response = await request.timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
      }
      final catalogue = Catalogue.fromJson(Map<String, dynamic>.from(decoded));
      // A cache write failure must not discard a valid live catalogue.
      try {
        await _cache.save(catalogue);
      } catch (_) {
        // The current response remains authoritative for this request.
      }
      return catalogue;
    } catch (e) {
      if (allowCacheFallback) {
        try {
          final cached = await _cache.read();
          if (cached != null) return cached;
        } catch (_) {
          // Preserve the original network/decoding failure for diagnostics.
        }
      }
      rethrow;
    }
  }
}
