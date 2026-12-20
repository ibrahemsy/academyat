import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/core/api_config.dart';

void main() {
  group('resolveApiBaseUrl', () {
    test('normalizes a configured HTTPS origin', () {
      expect(
        resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          configured: '  https://api.example.com/v1///  ',
          requireHttps: true,
        ),
        'https://api.example.com/v1',
      );
    });

    test('rejects credentials, query strings and fragments', () {
      for (final value in [
        'https://user:secret@api.example.com',
        'https://api.example.com?debug=true',
        'https://api.example.com#section',
      ]) {
        expect(
          () => resolveApiBaseUrl(
            isWeb: true,
            platform: TargetPlatform.linux,
            configured: value,
            requireHttps: true,
          ),
          throwsArgumentError,
          reason: 'Unsafe API URL should be rejected: $value',
        );
      }
    });

    test('rejects non-HTTPS URLs in release mode', () {
      expect(
        () => resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
          configured: 'http://api.example.com',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });

    test('allows HTTP only for explicit loopback local deployments in release mode', () {
      for (final value in [
        'http://localhost:8080',
        'http://127.0.0.1:8080',
        'http://[::1]:8080',
        'http://10.0.2.2:8080',
      ]) {
        expect(
          resolveApiBaseUrl(
            isWeb: true,
            platform: TargetPlatform.windows,
            configured: value,
            requireHttps: true,
          ),
          value,
          reason: 'Loopback-only local deployment should remain usable: $value',
        );
      }
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          configured: 'http://192.168.1.20:8080',
          requireHttps: true,
        ),
        throwsArgumentError,
      );
    });

    test('requires an explicit API URL in release mode', () {
      expect(
        () => resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          configured: '',
          requireHttps: true,
        ),
        throwsStateError,
      );
    });

    test('uses local development defaults only outside release mode', () {
      expect(
        resolveApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.windows,
          requireHttps: false,
        ),
        'http://localhost:8080',
      );
      expect(
        resolveApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
          requireHttps: false,
        ),
        'http://10.0.2.2:8080',
      );
    });
  });
}
