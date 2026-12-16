import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/catalogue.dart';

/// Lightweight offline snapshot of the last successful catalogue load.
class CatalogueCache {
  CatalogueCache({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _key = 'catalogue_cache_v1';

  Future<void> save(Catalogue catalogue) async {
    final payload = {
      'savedAt': DateTime.now().toIso8601String(),
      'academies': catalogue.academies
          .map((a) => {
                'id': a.id,
                'title': a.title,
                'stage': a.stage,
              })
          .toList(),
      'courses': catalogue.courses,
    };
    await _storage.write(key: _key, value: jsonEncode(payload));
  }

  Future<Catalogue?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return Catalogue.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }
}
