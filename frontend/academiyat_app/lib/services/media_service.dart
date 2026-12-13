import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import 'auth_service.dart';

class MediaService {
  MediaService({this.baseUrl, AuthService? auth})
      : _auth = auth ?? AuthService();

  final String? baseUrl;
  final AuthService _auth;

  String get _base => baseUrl ?? apiBaseUrl;

  /// Requests a short-lived stream URL for a media asset id.
  Future<String> resolveStreamUrl(String mediaId) async {
    final token = await _auth.readToken();
    final headers = <String, String>{};
    if (token != null) headers['Authorization'] = 'Bearer $token';

    final response = await http.get(
      Uri.parse('$_base/api/v1/media/${Uri.encodeComponent(mediaId)}/stream-url'),
      headers: headers,
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      if (response.statusCode == 302) {
        final loc = response.headers['location'];
        if (loc != null && loc.isNotEmpty) return loc;
      }
      throw Exception('تعذر الحصول على رابط الفيديو (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map) {
      final url = decoded['streamUrl'] ?? decoded['url'] ?? decoded['href'];
      if (url is String && url.isNotEmpty) return url;
    }
    if (decoded is String && decoded.isNotEmpty) return decoded;
    return '$_base/api/v1/media/${Uri.encodeComponent(mediaId)}/stream';
  }
}
