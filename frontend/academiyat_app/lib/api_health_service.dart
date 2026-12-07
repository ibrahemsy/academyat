import 'dart:convert';

import 'package:http/http.dart' as http;

/// A read-only snapshot of the public API readiness endpoint.
class ApiHealthSnapshot {
  const ApiHealthSnapshot({
    required this.httpStatus,
    required this.status,
    required this.service,
    required this.database,
    required this.version,
  });

  final int httpStatus;
  final String status;
  final String service;
  final String database;
  final String version;

  bool get isReady =>
      httpStatus == 200 && status == 'ready' && database == 'reachable';

  factory ApiHealthSnapshot.fromResponse(http.Response response) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected API health response.');
    }

    return ApiHealthSnapshot(
      httpStatus: response.statusCode,
      status: decoded['status']?.toString() ?? 'unknown',
      service: decoded['service']?.toString() ?? 'unknown',
      database: decoded['database']?.toString() ?? 'unknown',
      version: decoded['version']?.toString() ?? 'unknown',
    );
  }
}

class ApiHealthService {
  ApiHealthService({http.Client? client, this.timeout = const Duration(seconds: 8)})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  Future<ApiHealthSnapshot> check(String apiBaseUrl) async {
    final base = Uri.parse(apiBaseUrl.trim());
    if (!base.hasAuthority ||
        (base.scheme != 'http' && base.scheme != 'https') ||
        base.userInfo.isNotEmpty) {
      throw const FormatException('API address must be an HTTP or HTTPS origin.');
    }

    final endpoint = Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '${base.path.replaceFirst(RegExp(r'/+

    final response = await _client.get(
      endpoint,
      headers: const {'Accept': 'application/json'},
    ).timeout(timeout);

    return ApiHealthSnapshot.fromResponse(response);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
), '')}/api/v1/health/ready',
    );

    final response = await _client.get(
      endpoint,
      headers: const {'Accept': 'application/json'},
    ).timeout(timeout);

    return ApiHealthSnapshot.fromResponse(response);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
