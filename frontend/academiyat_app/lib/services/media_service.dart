import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';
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
  MediaService({this.baseUrl, AuthService? auth, http.Client? client})
      : _auth = auth ?? AuthService(),
        _client = client;

  final String? baseUrl;
  final AuthService _auth;
  final http.Client? _client;

  Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) =>
      _client?.get(uri, headers: headers) ?? http.get(uri, headers: headers);

  Future<http.StreamedResponse> _send(http.BaseRequest request) =>
      _client?.send(request) ?? request.send();

  String get _base => baseUrl ?? apiBaseUrl;

  /// Uploads a private PDF document for an independent educator credential.
  /// The server validates ownership, file signature, size and private storage.
  Future<Map<String, dynamic>> uploadCredentialEvidence(PlatformFile file) async {
    final extension = file.extension?.toLowerCase();
    if (extension != 'pdf' || file.size <= 0 || file.size > 50 * 1024 * 1024) {
      throw const FormatException('اختر ملف PDF صالحاً لا يتجاوز 50 ميغابايت.');
    }

    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }

    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$_base/api/v1/educator/credentials/evidence'),
    );
    request.headers['Authorization'] = 'Bearer $token';
    final contentType = MediaType('application', 'pdf');
    if (file.path != null && file.path!.isNotEmpty) {
      request.files.add(await http.MultipartFile.fromPath(
        'file',
        file.path!,
        filename: file.name,
        contentType: contentType,
      ));
    } else if (file.bytes != null && file.bytes!.isNotEmpty) {
      request.files.add(http.MultipartFile.fromBytes(
        'file',
        file.bytes!,
        filename: file.name,
        contentType: contentType,
      ));
    } else {
      throw const FormatException('تعذر قراءة الملف المحدد من الجهاز.');
    }

    final streamed = await _send(request).timeout(const Duration(minutes: 2));
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    final decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = decoded is Map ? decoded['code']?.toString() : null;
      final message = switch (code) {
        'invalid_evidence_pdf' => 'الملف غير صالح. يجب اختيار PDF لا يتجاوز 50 ميغابايت.',
        'evidence_pdf_signature_mismatch' => 'محتوى الملف لا يطابق صيغة PDF.',
        _ => decoded is Map
            ? (decoded['detail'] ?? decoded['title'] ?? decoded['message'])?.toString()
                ?? 'تعذر رفع مستند الاعتماد (HTTP ${response.statusCode}).'
            : 'تعذر رفع مستند الاعتماد (HTTP ${response.statusCode}).',
      };
      throw Exception(message);
    }
    if (decoded is! Map ||
        decoded['evidenceStorageKey'] is! String ||
        (decoded['evidenceStorageKey'] as String).isEmpty) {
      throw const FormatException('استجابة رفع مستند الاعتماد غير مكتملة.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  /// Requests a short-lived media capability from the authenticated /access endpoint.
  Future<MediaStreamAccess> resolveStreamAccess(String mediaId) async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }

    var response = await _get(
      Uri.parse('$_base/api/v1/media/${Uri.encodeComponent(mediaId)}/access'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    // Newly imported universal assets are stored in academy_content_assets;
    // older uploaded media continues to use academy_media_assets. Try the
    // legacy endpoint first and only fall back when it does not own this ID.
    if (response.statusCode == 404) {
      response = await _get(
        Uri.parse('$_base/api/v1/content-assets/${Uri.encodeComponent(mediaId)}/access'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
    }

    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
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
