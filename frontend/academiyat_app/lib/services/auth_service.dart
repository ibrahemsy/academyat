import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../core/api_config.dart';

const _tokenStorage = FlutterSecureStorage();

class AuthService {
  AuthService({this.baseUrl, FlutterSecureStorage? storage, http.Client? client})
      : _storage = storage ?? _tokenStorage,
        _client = client;

  final String? baseUrl;
  final FlutterSecureStorage _storage;
  final http.Client? _client;

  Future<http.Response> _post(Uri uri, {Map<String, String>? headers, Object? body}) =>
      _client?.post(uri, headers: headers, body: body) ?? http.post(uri, headers: headers, body: body);

  Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) =>
      _client?.get(uri, headers: headers) ?? http.get(uri, headers: headers);
  Future<bool>? _refreshInFlight;
  bool _isLoggingOut = false;
  int _logoutGeneration = 0;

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
    } else {
      await _storage.delete(key: tokenKey);
    }

    // A successful login/register/refresh response owns the complete session
    // credential pair. Never retain a refresh token from a previous account
    // when the current response does not issue one.
    final refresh = body['refreshToken']?.toString();
    await saveRefreshToken(refresh);
  }

  /// Coalesce concurrent refresh attempts so a rotating refresh token is
  /// never submitted multiple times by simultaneous feature requests.
  Future<bool> refreshAccessToken() {
    // Once logout begins, do not start a new rotation that could recreate a
    // credential after the local session has been cleared.
    if (_isLoggingOut) return Future<bool>.value(false);
    final active = _refreshInFlight;
    if (active != null) return active;

    late final Future<bool> shared;
    shared = _performRefreshAccessToken().whenComplete(() {
      if (identical(_refreshInFlight, shared)) {
        _refreshInFlight = null;
      }
    });
    _refreshInFlight = shared;
    return shared;
  }

  /// Attempts to exchange refresh token for a new access token.
  /// Returns true if a new access token was stored.
  Future<bool> _performRefreshAccessToken() async {
    final refresh = await readRefreshToken();
    if (refresh == null || refresh.isEmpty) return false;
    try {
      final response = await _post(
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

  /// Returns an access token only while it is safely inside its validity window.
  /// Refreshes expired/near-expiry tokens once on demand.
  bool _isAccessTokenUsable(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return false;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map) return false;
      final exp = payload['exp'];
      if (exp is! num) return false;
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(
        exp.toInt() * 1000,
        isUtc: true,
      );
      // Refresh slightly early to avoid sending a token that expires in flight.
      return expiresAt.isAfter(
        DateTime.now().toUtc().add(const Duration(seconds: 60)),
      );
    } catch (_) {
      return false;
    }
  }

  Future<String?> ensureAccessToken() async {
    if (_isLoggingOut) return null;
    final logoutGeneration = _logoutGeneration;
    final current = await readToken();
    if (logoutGeneration != _logoutGeneration || _isLoggingOut) return null;
    if (current != null && current.isNotEmpty && _isAccessTokenUsable(current)) {
      return current;
    }

    final ok = await refreshAccessToken();
    if (logoutGeneration != _logoutGeneration || _isLoggingOut) return null;
    if (ok) {
      final refreshed = await readToken();
      if (logoutGeneration != _logoutGeneration || _isLoggingOut) return null;
      if (refreshed != null && refreshed.isNotEmpty &&
          _isAccessTokenUsable(refreshed)) {
        return refreshed;
      }
    }

    // A failed refresh may be caused by a temporary network/server problem.
    // Keep the refresh credential so the next request can retry; only discard
    // the unusable access token. refreshAccessToken already clears both tokens
    // when the server explicitly rejects the refresh credential (401/403).
    await _storage.delete(key: tokenKey);
    return null;
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await _post(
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
      final message = response.statusCode == 401
          ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة، أو الحساب غير متاح.'
          : switch (code) {
        'invalid_credentials' => 'البريد أو كلمة المرور غير صحيحة.',
        'account_disabled' => 'تم تعطيل هذا الحساب.',
        'email_not_verified' || 'email_verification_required' =>
          'يجب تأكيد البريد الإلكتروني أولاً. يمكنك طلب رابط تأكيد جديد.',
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
    final normalizedAcademyId = academyId?.trim() ?? '';
    if (normalizedAcademyId.isEmpty) {
      throw ArgumentError('رمز الأكاديمية مطلوب لإنشاء الحساب.');
    }
    payload['academyId'] = normalizedAcademyId;

    final response = await _post(
          Uri.parse('$_base/api/v1/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));

    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode != 200 && response.statusCode != 201 &&
        response.statusCode != 202) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'email_already_registered' => 'هذا البريد مسجل مسبقاً.',
        'membership_already_exists' => 'هذا الحساب منضم إلى الأكاديمية مسبقاً.',
        'academy_not_found' => 'رمز الأكاديمية غير صحيح أو الأكاديمية غير موجودة.',
        'registration_invite_only' => 'هذه الأكاديمية تتطلب دعوة للانضمام.',
        'registration_disabled' => 'التسجيل العام معطل حالياً.',
        'password_policy' => 'كلمة المرور لا تحقق شروط الأمان؛ استخدم 12 محرفاً على الأقل.',
        'weak_password' => 'كلمة المرور ضعيفة.',
        'invalid_email' => 'صيغة البريد الإلكتروني غير صحيحة.',
        'invalid_display_name' => 'الاسم المعروض مطلوب ويجب ألا يتجاوز 100 محرف.',
        _ => response.statusCode == 403
            ? 'التسجيل العام معطل أو يتطلب موافقة/دعوة من الأكاديمية.'
            : (body is Map ? (body['message'] ?? body['title'] ?? body['detail']) : null)
                    ?.toString() ??
                'تعذر إنشاء الحساب (HTTP ${response.statusCode})',
      };
      throw Exception(message);
    }

    if (body is Map) {
      if (response.statusCode == 202 || body['emailVerificationRequired'] == true) {
        await clearToken();
        return Map<String, dynamic>.from(body);
      }
      await _persistAuthBody(body);
      return Map<String, dynamic>.from(body);
    }
    return {};
  }

  Future<Map<String, dynamic>> requestEmailVerification({
    required String email,
  }) async {
    final response = await _post(
          Uri.parse('$_base/api/v1/auth/email-verification/request'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'email': email.trim()}),
        )
        .timeout(const Duration(seconds: 15));
    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 202) {
      final code = body is Map ? body['code']?.toString() : null;
      final message = code == 'email_verification_delivery_unavailable'
          ? 'خدمة إرسال رسائل التأكيد غير مهيأة حالياً.'
          : (body is Map ? (body['message'] ?? body['title'] ?? body['detail']) : null)
                  ?.toString() ??
              'تعذر طلب رابط تأكيد البريد (HTTP ${response.statusCode}).';
      throw Exception(message);
    }
    return body is Map ? Map<String, dynamic>.from(body) : {};
  }

  Future<Map<String, dynamic>> confirmEmailVerification({
    required String token,
  }) async {
    final response = await _post(
          Uri.parse('$_base/api/v1/auth/email-verification/confirm'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'token': token}),
        )
        .timeout(const Duration(seconds: 15));
    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      final message = (body is Map ? (body['message'] ?? body['title'] ?? body['detail']) : null)
              ?.toString() ??
          'رابط تأكيد البريد غير صالح أو منتهي الصلاحية.';
      throw Exception(message);
    }
    return body is Map ? Map<String, dynamic>.from(body) : {};
  }

  /// Loads the authenticated account profile and active role memberships.
  /// The server remains authoritative for all permission checks.
  Future<Map<String, dynamic>?> fetchCurrentUser() async {
    final token = await ensureAccessToken();
    if (token == null || token.isEmpty) return null;
    final response = await _get(
      Uri.parse('$_base/api/v1/auth/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 || response.statusCode == 403) {
      await clearToken();
      return null;
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل صلاحيات الحساب (HTTP ${response.statusCode}).');
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map) throw Exception('استجابة ملف المستخدم غير صالحة.');
    return Map<String, dynamic>.from(body);
  }

  /// A creator workspace is a separate capability, not a global account role.
  Future<bool> hasCreatorWorkspace() async {
    final token = await ensureAccessToken();
    if (token == null || token.isEmpty) return false;
    final response = await _get(
      Uri.parse('$_base/api/v1/creator/workspace'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) return false;
    if (response.statusCode == 401 || response.statusCode == 403) {
      await clearToken();
      return false;
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر التحقق من مساحة المنشئ (HTTP ${response.statusCode}).');
    }
    return true;
  }

  Future<void> requestPasswordReset({required String email}) async {
    final response = await _post(
      Uri.parse('$_base/api/v1/auth/password-reset/request'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim()}),
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode == 202) return;
    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    final code = body is Map ? body['code']?.toString() : null;
    if (response.statusCode == 503 && code == 'password_reset_delivery_unavailable') {
      throw Exception('خدمة إرسال رسائل الاستعادة غير مهيأة حالياً. يرجى التواصل مع إدارة المنصة.');
    }
    throw Exception('تعذر طلب استعادة كلمة المرور (HTTP ${response.statusCode}).');
  }

  Future<void> confirmPasswordReset({
    required String token,
    required String newPassword,
  }) async {
    final response = await _post(
      Uri.parse('$_base/api/v1/auth/password-reset/confirm'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'token': token.trim(), 'newPassword': newPassword}),
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode == 200) {
      // A successful reset revokes refresh sessions server-side; clear this device too.
      await clearToken();
      return;
    }
    final body = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    final code = body is Map ? body['code']?.toString() : null;
    if (code == 'password_policy') {
      throw Exception('كلمة المرور الجديدة يجب أن تتكون من 12 محرفاً على الأقل.');
    }
    if (code == 'invalid_or_expired_reset_token') {
      throw Exception('رابط الاستعادة غير صالح أو انتهت صلاحيته أو سبق استخدامه.');
    }
    throw Exception('تعذر تغيير كلمة المرور (HTTP ${response.statusCode}).');
  }

  Future<void> logout() async {
    _logoutGeneration++;
    _isLoggingOut = true;
    try {
      // A refresh already in flight may rotate the credential. Wait for it,
      // then revoke the newest token rather than leaving its replacement alive.
      final activeRefresh = _refreshInFlight;
      if (activeRefresh != null) {
        try {
          await activeRefresh;
        } catch (_) {
          // Continue with local sign-out even if refresh failed.
        }
      }

      final refresh = await readRefreshToken();
      if (refresh != null && refresh.isNotEmpty) {
        try {
          await _post(
                Uri.parse('$_base/api/v1/auth/logout'),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({'refreshToken': refresh}),
              )
              .timeout(const Duration(seconds: 10));
        } catch (_) {
          // Local sign-out must still complete when the server is unreachable.
        }
      }
      await clearToken();
    } finally {
      _isLoggingOut = false;
    }
  }
}
