import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  test('Android emulator uses the host bridge for the local API', () {
    expect(
      resolveApiBaseUrl(isWeb: false, platform: TargetPlatform.android),
      'http://10.0.2.2:8080',
    );
  });

  test('desktop and web use the local loopback API by default', () {
    expect(
      resolveApiBaseUrl(isWeb: true, platform: TargetPlatform.android),
      'http://localhost:8080',
    );
    expect(
      resolveApiBaseUrl(isWeb: false, platform: TargetPlatform.windows),
      'http://localhost:8080',
    );
  });

  test('an explicit local network API address overrides defaults', () {
    expect(
      resolveApiBaseUrl(
        isWeb: false,
        platform: TargetPlatform.android,
        configured: 'http://192.168.1.20:8080/',
      ),
      'http://192.168.1.20:8080',
    );
  });


  test('release builds reject non-HTTPS API endpoints', () {
    expect(
      () => resolveApiBaseUrl(
        isWeb: false,
        platform: TargetPlatform.android,
        configured: 'http://academy-api.local',
        requireHttps: true,
      ),
      throwsArgumentError,
    );
  });

  test('release builds require an explicitly configured API endpoint', () {
    expect(
      () => resolveApiBaseUrl(
        isWeb: false,
        platform: TargetPlatform.android,
        requireHttps: true,
      ),
      throwsStateError,
    );
  });

  test('release builds accept an explicit HTTPS API endpoint', () {
    expect(
      resolveApiBaseUrl(
        isWeb: false,
        platform: TargetPlatform.android,
        configured: 'https://academy-api.example',
        requireHttps: true,
      ),
      'https://academy-api.example',
    );
  });


  test('API endpoint rejects unsupported schemes and embedded credentials', () {
    for (final endpoint in [
      'ftp://academy-api.example',
      'https://user:password@academy-api.example',
      'https://academy-api.example?token=secret',
      'https://academy-api.example#fragment',
    ]) {
      expect(
        () => resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
          configured: endpoint,
        ),
        throwsArgumentError,
      );
    }
  });

  test('weighted progress ignores enrollments without tracked lessons', () {
    expect(
      calculateWeightedLearningProgress([
        {'trackedLessons': 10, 'averageProgressPercent': 50},
        {'trackedLessons': 0, 'averageProgressPercent': 100},
      ]),
      50,
    );
  });
}