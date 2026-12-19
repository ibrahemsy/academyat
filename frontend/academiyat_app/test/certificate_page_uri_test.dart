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


    test('rejects API URLs containing credentials or query parameters', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://user:secret@academy.example/api',
          certificateNumber: 'ACA-VALID',
        ),
        throwsArgumentError,
      );
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://academy.example/api?token=secret',
          certificateNumber: 'ACA-VALID',
        ),
        throwsArgumentError,
      );
    });

    test('rejects an empty certificate number', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://academy.example/api',
          certificateNumber: '   ',
        ),
        throwsArgumentError,
      );
    });

    test('rejects non-HTTP certificate page URLs', () {
      expect(
        () => buildCertificatePageUri(
          apiUrl: 'https://api.academy.example',
          pageUrl: 'javascript:alert(1)',
          certificateNumber: 'ACA-VALID',
        ),
        throwsArgumentError,
      );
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
