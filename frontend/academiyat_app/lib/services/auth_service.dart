import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';

const _tokenStorage = FlutterSecureStorage();

class AuthService {
  AuthService({this.baseUrl, FlutterSecureStorage? storage})
      : _storage = storage ?? _tokenStorage;

  final String? baseUrl;
  final FlutterSecureStorage _storage;

  String get _base => baseUrl ?? apiBaseUrl;

  static const tokenKey = 'access_token';

  Future<String?> readToken() => _storage.read(key: tokenKey);

  Future<void> saveToken(String token) =>
      _storage.write(key: tokenKey, value: token);

  Future<void> clearToken() => _storage.delete(key: tokenKey);

  Future<bool> get isLoggedIn async {
    final t = await readToken();
    return t != null && t.isNotEmpty;
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await http
        .post(
          Uri.parse('$_base/api/v1/auth/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 15));

    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode != 200) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'invalid_credentials' => 'البريد أو كلمة المرور غير صحيحة.',
        'account_disabled' => 'تم تعطيل هذا الحساب.',
        'email_not_verified' => 'يجب تفعيل البريد الإلكتروني أولاً.',
        _ => (body is Map ? (body['message'] ?? body['title'] ?? body['detail']) : null)
                ?.toString() ??
            'تعذر تسجيل الدخول (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    final token = body is Map ? body['accessToken']?.toString() : null;
    if (token == null || token.isEmpty) {
      throw Exception('لم يُرجع الخادم رمز الدخول.');
    }
    await saveToken(token);
    return Map<String, dynamic>.from(body as Map);
  }

  Future<Map<String, dynamic>> registerStudent({
    required String email,
    required String password,
    required String displayName,
    String? academyId,
  }) async {
    final payload = <String, dynamic>{
      'email': email.trim(),
      'password': password,
      'displayName': displayName.trim(),
    };
    if (academyId != null && academyId.isNotEmpty) {
      payload['academyId'] = academyId;
    }

    final response = await http
        .post(
          Uri.parse('$_base/api/v1/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));

    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode != 200 && response.statusCode != 201) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'email_already_registered' => 'هذا البريد مسجل مسبقاً.',
        'registration_disabled' => 'التسجيل العام معطل حالياً.',
        'weak_password' => 'كلمة المرور ضعيفة.',
        _ => (body is Map ? (body['message'] ?? body['title']) : null)?.toString() ??
            'تعذر إنشاء الحساب (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    final token = body is Map ? body['accessToken']?.toString() : null;
    if (token != null && token.isNotEmpty) {
      await saveToken(token);
    }
    return Map<String, dynamic>.from(body as Map? ?? {});
  }

  Future<void> logout() => clearToken();
}
