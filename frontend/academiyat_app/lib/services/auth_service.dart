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
  static const refreshTokenKey = 'refresh_token';

  Future<String?> readToken() => _storage.read(key: tokenKey);
  Future<String?> readRefreshToken() => _storage.read(key: refreshTokenKey);

  Future<void> saveToken(String token) =>
      _storage.write(key: tokenKey, value: token);

  Future<void> saveRefreshToken(String? token) async {
    if (token == null || token.isEmpty) {
      await _storage.delete(key: refreshTokenKey);
    } else {
      await _storage.write(key: refreshTokenKey, value: token);
    }
  }

  Future<void> clearToken() async {
    await _storage.delete(key: tokenKey);
    await _storage.delete(key: refreshTokenKey);
  }

  Future<bool> get isLoggedIn async {
    // A missing access token does not necessarily mean the user is signed out:
    // a stored refresh token may still restore the session.
    final token = await ensureAccessToken();
    return token != null && token.isNotEmpty;
  }

  Future<void> _persistAuthBody(Map body) async {
    final token = body['accessToken']?.toString();
    if (token != null && token.isNotEmpty) {
      await saveToken(token);
    }
    final refresh = body['refreshToken']?.toString();
    if (refresh != null && refresh.isNotEmpty) {
      await saveRefreshToken(refresh);
    }
  }

  /// Attempts to exchange refresh token for a new access token.
  /// Returns true if a new access token was stored.
  Future<bool> refreshAccessToken() async {
    final refresh = await readRefreshToken();
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final response = await http
          .post(
            Uri.parse('$_base/api/v1/auth/refresh'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refresh}),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        if (response.statusCode == 401 || response.statusCode == 403) {
          await clearToken();
        }
        return false;
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is! Map) return false;
      await _persistAuthBody(body);
      final access = body['accessToken']?.toString();
      return access != null && access.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Returns a valid access token, refreshing once on demand if needed.
  Future<String?> ensureAccessToken() async {
    final current = await readToken();
    if (current != null && current.isNotEmpty) return current;
    final ok = await refreshAccessToken();
    if (ok) return readToken();
    return null;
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

    if (body is! Map) throw Exception('استجابة تسجيل الدخول غير صالحة.');
    final token = body['accessToken']?.toString();
    if (token == null || token.isEmpty) {
      throw Exception('لم يُرجع الخادم رمز الدخول.');
    }
    await _persistAuthBody(body);
    return Map<String, dynamic>.from(body);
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

    if (body is Map) {
      await _persistAuthBody(body);
      return Map<String, dynamic>.from(body);
    }
    return {};
  }

  Future<void> logout() => clearToken();
}
