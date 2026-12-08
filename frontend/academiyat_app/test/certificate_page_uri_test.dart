import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('buildCertificatePageUri', () {
    test('uses the API host by default and encodes the certificate number', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://academy.example/api-root/',
        certificateNumber: 'ACA-20261205-0123456789abcdef0123456789abcdef',
      );

      expect(uri.origin, 'https://academy.example');
      expect(uri.path, '/api-root/certificate.html');
      expect(uri.queryParameters['api'], 'https://academy.example/api-root');
      expect(uri.queryParameters['code'],
          'ACA-20261205-0123456789abcdef0123456789abcdef');
    });

    test('supports a separately hosted certificate page', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://api.academy.example',
        pageUrl: 'https://academy.example/certificate.html',
        certificateNumber: 'ACA-20261205-0123456789abcdef0123456789abcdef',
      );

      expect(uri.origin, 'https://academy.example');
      expect(uri.path, '/certificate.html');
      expect(uri.queryParameters['api'], 'https://api.academy.example');
      expect(uri.queryParameters['code'], startsWith('ACA-'));
    });

    test('preserves unrelated query parameters on a separately hosted page', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://api.academy.example/',
        pageUrl: 'https://academy.example/certificate.html?lang=ar&theme=dark#verify',
        certificateNumber: 'ACA-20261205-0123456789abcdef0123456789abcdef',
      );

      expect(uri.queryParameters['lang'], 'ar');
      expect(uri.queryParameters['theme'], 'dark');
      expect(uri.queryParameters['api'], 'https://api.academy.example');
      expect(uri.queryParameters['code'],
          'ACA-20261205-0123456789abcdef0123456789abcdef');
      expect(uri.fragment, 'verify');
    });
  });
}
