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

  test('media stream URL must stay on the configured API origin', () {
    final uri = validateMediaStreamUri(
      apiUrl: 'https://academy.example',
      streamUrl: 'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream',
    );
    expect(uri.host, 'academy.example');
    expect(uri.path, contains('/api/v1/media/'));
  });

  test('PDF media capability query is accepted only on the API stream route', () {
    expect(
      validateMediaStreamUri(
        apiUrl: 'https://academy.example',
        streamUrl: 'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream?token=short-lived',
      ).queryParameters['token'],
      'short-lived',
    );
  });

  test('media stream URL rejects foreign origins and insecure downgrade', () {
    for (final endpoint in [
      'https://attacker.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream',
      'http://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream',
      '//academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream',
    ]) {
      expect(
        () => validateMediaStreamUri(
          apiUrl: 'https://academy.example',
          streamUrl: endpoint,
        ),
        throwsFormatException,
      );
    }
  });

  test('media stream URL rejects credentials, fragments and unexpected query parameters', () {
    for (final endpoint in [
      'https://user@academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream',
      'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream#fragment',
      'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream?redirect=https://attacker.example',
      'https://academy.example/api/v1/media/not-a-guid/stream',
    ]) {
      expect(
        () => validateMediaStreamUri(
          apiUrl: 'https://academy.example',
          streamUrl: endpoint,
        ),
        throwsFormatException,
      );
    }
  });

  test('media stream URL requires a canonical GUID and a single non-empty token', () {
    for (final endpoint in [
      'https://academy.example/api/v1/media/------------------------------------/stream',
      'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream?token=one&token=two',
      'https://academy.example/api/v1/media/123e4567-e89b-12d3-a456-426614174000/stream?token=',
      'https://academy.example/api/v1/media/123e4567e89b12d3a456426614174000/stream',
    ]) {
      expect(
        () => validateMediaStreamUri(
          apiUrl: 'https://academy.example',
          streamUrl: endpoint,
        ),
        throwsFormatException,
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