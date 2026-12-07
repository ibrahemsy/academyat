import 'package:academiyat_app/api_base_url.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveAcademiyatApiBaseUrl', () {
    test('uses the Android emulator host bridge by default', () {
      expect(
        resolveAcademiyatApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
        ),
        'http://10.0.2.2:8080',
      );
    });

    test('keeps localhost for web and desktop clients', () {
      expect(
        resolveAcademiyatApiBaseUrl(
          isWeb: true,
          platform: TargetPlatform.android,
        ),
        'http://localhost:8080',
      );
      expect(
        resolveAcademiyatApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.windows,
        ),
        'http://localhost:8080',
      );
    });

    test('prefers a valid configured URL and removes trailing slashes', () {
      expect(
        resolveAcademiyatApiBaseUrl(
          isWeb: false,
          platform: TargetPlatform.android,
          configuredUrl: 'https://academy.example/api-root/// ',
        ),
        'https://academy.example/api-root',
      );
    });

    test('rejects unsafe or unsupported configured URLs', () {
      for (final value in [
        'file:///tmp/api',
        'https://user:pass@example.com',
        'https:///missing-host',
        'https://academy.example/api?tenant=one',
        'https://academy.example/api#fragment',
        'not a url',
      ]) {
        expect(
          () => resolveAcademiyatApiBaseUrl(
            isWeb: false,
            platform: TargetPlatform.android,
            configuredUrl: value,
          ),
          throwsArgumentError,
          reason: value,
        );
      }
    });
  });
}
