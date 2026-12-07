import 'package:flutter/foundation.dart';

/// Resolves the API origin for the current client platform.
///
/// Android emulators cannot reach services on the host machine through
/// `localhost`; the standard emulator bridge address is used by default.
/// Physical Android devices should pass their reachable server URL through
/// `--dart-define=ACADEMIYAT_API_URL=https://...`.
String resolveAcademiyatApiBaseUrl({
  required bool isWeb,
  required TargetPlatform platform,
  String configuredUrl = '',
}) {
  final configured = configuredUrl.trim();
  if (configured.isNotEmpty) {
    final uri = Uri.tryParse(configured);
    if (uri == null ||
        !uri.isAbsolute ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !const {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      throw ArgumentError.value(
        configuredUrl,
        'configuredUrl',
        'ACADEMIYAT_API_URL must be an absolute HTTP(S) URL without credentials.',
      );
    }
    return configured.replaceFirst(RegExp(r'/+$'), '');
  }

  if (!isWeb && platform == TargetPlatform.android) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://localhost:8080';
}
