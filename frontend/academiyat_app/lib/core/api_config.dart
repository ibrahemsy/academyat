import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb, kReleaseMode;

const configuredApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: '',
);

const certificatePageBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_CERTIFICATE_PAGE_URL',
  defaultValue: '',
);

bool _isLocalLoopbackHost(String host) {
  final normalized = host.toLowerCase().replaceAll('[', '').replaceAll(']', '');
  return const {
    'localhost',
    '127.0.0.1',
    '::1',
    // Android emulator bridge to the host machine.
    '10.0.2.2',
  }.contains(normalized);
}

String resolveApiBaseUrl({
  required bool isWeb,
  required TargetPlatform platform,
  String configured = '',
  bool requireHttps = kReleaseMode,
}) {
  var override = configured.trim();
  if (override.isNotEmpty) {
    while (override.endsWith('/')) {
      override = override.substring(0, override.length - 1);
    }
    final parsed = Uri.tryParse(override);
    final scheme = parsed?.scheme.toLowerCase();
    if (parsed == null ||
        !parsed.hasScheme ||
        parsed.host.isEmpty ||
        (scheme != 'http' && scheme != 'https') ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw ArgumentError.value(
        configured,
        'configured',
        'API URL must be an absolute HTTP(S) URL without credentials, query, or fragment.',
      );
    }
    if (requireHttps && scheme != 'https' && !_isLocalLoopbackHost(parsed.host)) {
      throw ArgumentError.value(
        configured,
        'configured',
        'Release builds require HTTPS except for loopback-only local deployments.',
      );
    }
    return override;
  }
  if (requireHttps) {
    throw StateError(
      'Release builds require --dart-define=ACADEMIYAT_API_URL=https://your-api-host',
    );
  }
  if (isWeb || platform != TargetPlatform.android) {
    return 'http://localhost:8080';
  }
  // Android emulator reaches the host computer through 10.0.2.2.
  return 'http://10.0.2.2:8080';
}

String get apiBaseUrl => resolveApiBaseUrl(
      isWeb: kIsWeb,
      platform: defaultTargetPlatform,
      configured: configuredApiBaseUrl,
    );

Uri buildCertificatePageUri({
  required String apiUrl,
  required String certificateNumber,
  String? pageUrl,
  bool requireHttps = false,
}) {
  final code = certificateNumber.trim();
  if (code.isEmpty) {
    throw ArgumentError.value(
      certificateNumber,
      'certificateNumber',
      'Certificate number is required.',
    );
  }

  Uri parseSafeHttpUrl(String value, String argumentName) {
    final parsed = Uri.tryParse(value.trim());
    final scheme = parsed?.scheme.toLowerCase();
    if (parsed == null ||
        !parsed.hasScheme ||
        parsed.host.isEmpty ||
        (scheme != 'http' && scheme != 'https') ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw ArgumentError.value(
        value,
        argumentName,
        'URL must be an absolute HTTP(S) URL without credentials, query, or fragment.',
      );
    }
    if (requireHttps && scheme != 'https') {
      throw ArgumentError.value(
        value,
        argumentName,
        'Certificate pages require HTTPS.',
      );
    }
    return parsed;
  }

  final api = parseSafeHttpUrl(apiUrl, 'apiUrl');
  final normalizedApi = api.replace(
    path: api.path.replaceFirst(RegExp(r'/+$'), ''),
  );
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? normalizedApi.replace(
          path: '${normalizedApi.path}/certificate.html',
        )
      : parseSafeHttpUrl(configuredPage, 'pageUrl');

  return page.replace(queryParameters: {
    'api': normalizedApi.toString(),
    'code': code,
  });
}
