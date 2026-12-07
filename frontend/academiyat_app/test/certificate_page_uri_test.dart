import 'package:flutter_test/flutter_test.dart';
import 'package:academiyat_app/main.dart';

void main() {
  group('buildCertificatePageUri', () {
    test('uses the API host as the non-web fallback and encodes the certificate number', () {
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

    test('resolves the web certificate page from the Flutter hosting origin', () {
      final uri = buildCertificatePageUri(
        apiUrl: 'https://api.academy.example/v1/',
        certificateNumber: 'ACA-20261205-0123456789abcdef0123456789abcdef',
        isWeb: true,
        webBaseUri: Uri.parse('https://academy.example/portal/'),
      );

      expect(uri.origin, 'https://academy.example');
      expect(uri.path, '/certificate.html');
      expect(uri.queryParameters['api'], 'https://api.academy.example/v1');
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
  });
}
