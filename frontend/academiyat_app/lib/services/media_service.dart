import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';
import 'auth_service.dart';

class MediaStreamAccess {
  const MediaStreamAccess({
    required this.streamUrl,
    required this.mediaAccessToken,
  });

  final String streamUrl;
  final String mediaAccessToken;
}

class MediaService {
  MediaService({this.baseUrl, AuthService? auth})
      : _auth = auth ?? AuthService();

  final String? baseUrl;
  final AuthService _auth;

  String get _base => baseUrl ?? apiBaseUrl;

  /// Requests a short-lived media capability from the authenticated /access endpoint.
  Future<MediaStreamAccess> resolveStreamAccess(String mediaId) async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }

    final response = await http.get(
      Uri.parse('$_base/api/v1/media/${Uri.encodeComponent(mediaId)}/access'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception('تعذر الحصول على صلاحية فتح الملف (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      throw const FormatException('استجابة صلاحية الوسائط غير صحيحة.');
    }
    final streamUrl = decoded['streamUrl']?.toString() ?? '';
    final mediaToken = decoded['mediaAccessToken']?.toString() ?? '';
    if (streamUrl.isEmpty || mediaToken.isEmpty) {
      throw const FormatException('الخادم لم يُرجع رابط ورمز وصول الوسائط.');
    }
    return MediaStreamAccess(
      streamUrl: streamUrl,
      mediaAccessToken: mediaToken,
    );
  }
}
