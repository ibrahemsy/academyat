import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../lib/services/auth_service.dart';

class _MemoryAuthService extends AuthService {
  _MemoryAuthService({
    required http.Client client,
    String? accessToken,
    String? refreshToken,
  })  : _accessToken = accessToken,
        _refreshToken = refreshToken,
        super(baseUrl: 'https://api.example.test', client: client);

  String? _accessToken;
  String? _refreshToken;

  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;

  @override
  Future<String?> readToken() async => _accessToken;

  @override
  Future<String?> readRefreshToken() async => _refreshToken;

  @override
  Future<void> saveToken(String token) async => _accessToken = token;

  @override
  Future<void> saveRefreshToken(String? token) async => _refreshToken = token;

  @override
  Future<void> clearToken() async {
    _accessToken = null;
    _refreshToken = null;
  }
}

http.Response _json(Object body, {int statusCode = 200}) => http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

class _DelayedReadAuthService extends _MemoryAuthService {
  _DelayedReadAuthService({
    required super.client,
    required this.readGate,
    super.refreshToken,
  });

  final Completer<String?> readGate;

  @override
  Future<String?> readToken() => readGate.future;
}

void main() {
  group('AuthService refresh lifecycle', () {
    test('coalesces concurrent refresh requests and persists the rotated pair',
        () async {
      final response = Completer<http.Response>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/refresh');
        expect(jsonDecode(request.body), {'refreshToken': 'old-refresh'});
        return response.future;
      });
      final auth = _MemoryAuthService(
        client: client,
        refreshToken: 'old-refresh',
      );

      final first = auth.refreshAccessToken();
      final second = auth.refreshAccessToken();
      expect(identical(first, second), isTrue);
      await Future<void>.delayed(Duration.zero);
      response.complete(_json({
        'accessToken': 'new-access',
        'refreshToken': 'rotated-refresh',
      }));

      expect(await first, isTrue);
      expect(await second, isTrue);
      expect(requestCount, 1);
      expect(auth.accessToken, 'new-access');
      expect(auth.refreshToken, 'rotated-refresh');
    });

    test('clears both credentials when the server rejects refresh token',
        () async {
      final auth = _MemoryAuthService(
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/refresh');
          return _json({'code': 'invalid_refresh_token'}, statusCode: 401);
        }),
        accessToken: 'expired-access',
        refreshToken: 'revoked-refresh',
      );

      expect(await auth.refreshAccessToken(), isFalse);
      expect(auth.accessToken, isNull);
      expect(auth.refreshToken, isNull);
    });

    test('logout waits for refresh rotation and revokes the newest refresh token',
        () async {
      final refreshResponse = Completer<http.Response>();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        if (request.url.path == '/api/v1/auth/refresh') {
          return refreshResponse.future;
        }
        expect(request.url.path, '/api/v1/auth/logout');
        expect(jsonDecode(request.body), {'refreshToken': 'rotated-refresh'});
        return http.Response('', 204);
      });
      final auth = _MemoryAuthService(
        client: client,
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      );

      final refresh = auth.refreshAccessToken();
      await Future<void>.delayed(Duration.zero);
      final logout = auth.logout();
      await Future<void>.delayed(Duration.zero);

      expect(requests.map((request) => request.url.path).toList(),
          ['/api/v1/auth/refresh']);

      refreshResponse.complete(_json({
        'accessToken': 'new-access',
        'refreshToken': 'rotated-refresh',
      }));
      expect(await refresh, isTrue);
      await logout;

      expect(requests.map((request) => request.url.path).toList(), [
        '/api/v1/auth/refresh',
        '/api/v1/auth/logout',
      ]);
      expect(auth.accessToken, isNull);
      expect(auth.refreshToken, isNull);
    });
  });

  test('an access-token read started before logout cannot return a stale token',
      () async {
    final readGate = Completer<String?>();
    final auth = _DelayedReadAuthService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/logout');
        expect(jsonDecode(request.body), {'refreshToken': 'active-refresh'});
        return http.Response('', 204);
      }),
      readGate: readGate,
      refreshToken: 'active-refresh',
    );

    final pendingToken = auth.ensureAccessToken();
    await Future<void>.delayed(Duration.zero);
    await auth.logout();
    readGate.complete('stale-access-token');

    expect(await pendingToken, isNull);
    expect(auth.refreshToken, isNull);
  });

  test('a login response without refresh token cannot retain a previous account token',
      () async {
    final auth = _MemoryAuthService(
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/auth/login');
        expect(jsonDecode(request.body), {
          'email': 'learner@example.com',
          'password': 'StrongPassword123!',
        });
        return _json({'accessToken': 'new-account-access'});
      }),
      refreshToken: 'previous-account-refresh',
    );

    await auth.login(
      email: ' learner@example.com ',
      password: 'StrongPassword123!',
    );

    expect(auth.accessToken, 'new-account-access');
    expect(auth.refreshToken, isNull);
  });
}
