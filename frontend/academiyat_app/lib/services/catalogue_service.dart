import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import '../models/catalogue.dart';

class CatalogueService {
  CatalogueService({this.baseUrl});

  final String? baseUrl;

  String get _base => baseUrl ?? apiBaseUrl;

  Future<Catalogue> load() async {
    final response = await http
        .get(Uri.parse('$_base/api/v1/catalog/courses'))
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
