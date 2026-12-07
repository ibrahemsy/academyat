import 'dart:convert';

import 'package:http/http.dart' as http;

/// Loads only publicly visible creator courses from the reviewed marketplace.
class CreatorMarketplaceCatalogService {
  CreatorMarketplaceCatalogService({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  })  : _baseUrl = baseUrl,
        _client = client ?? http.Client(),
        _ownsClient = client == null;

  final String _baseUrl;
  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  Future<List<Map<String, dynamic>>> load() async {
    final base = Uri.tryParse(_baseUrl.trim());
    if (base == null ||
        !base.hasAuthority ||
        (base.scheme != 'http' && base.scheme != 'https') ||
        base.userInfo.isNotEmpty) {
      throw const FormatException(
        'API address must be an HTTP or HTTPS origin.',
      );
    }

    final prefix = base.path.replaceFirst(RegExp(r'/+$'), '');
    final endpoint = base.replace(
      path: '$prefix/api/v1/creator/catalog/courses',
      query: null,
      fragment: null,
    );

    final response = await _client
        .get(endpoint, headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw Exception(
        'تعذر تحميل دورات المدرّسين المستقلين (HTTP ${response.statusCode})',
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) {
      throw const FormatException(
        'صيغة فهرس الدورات المستقلة غير صحيحة',
      );
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
