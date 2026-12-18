import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/catalogue.dart';

/// Lightweight offline snapshot of the last successful catalogue load.
class CatalogueCache {
  CatalogueCache({
    FlutterSecureStorage? storage,
    Future<String?> Function(String key)? readValue,
    Future<void> Function(String key, String value)? writeValue,
  })  : _storage = storage ?? const FlutterSecureStorage(),
        _readValue = readValue,
        _writeValue = writeValue;

  final FlutterSecureStorage _storage;
  final Future<String?> Function(String key)? _readValue;
  final Future<void> Function(String key, String value)? _writeValue;

  Future<String?> _read(String key) =>
      _readValue?.call(key) ?? _storage.read(key: key);

  Future<void> _write(String key, String value) =>
      _writeValue?.call(key, value) ?? _storage.write(key: key, value: value);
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
    await _write(_key, jsonEncode(payload));
  }

  Future<Catalogue?> read() async {
    final raw = await _read(_key);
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
