import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../lib/services/auth_service.dart';
import '../../lib/services/media_service.dart';

class _MediaAuth extends AuthService {
  _MediaAuth() : super(baseUrl: 'https://api.example.test');

  bool cleared = false;

  @override
  Future<String?> ensureAccessToken() async => 'valid-access-token';

  @override
  Future<void> clearToken() async => cleared = true;
}

void main() {
  group('MediaService expired-session handling', () {
    test('clears auth before parsing a malformed unauthorized upload response',
        () async {
      final auth = _MediaAuth();
      final service = MediaService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/educator/credentials/evidence');
          return http.Response('not-json', 401);
        }),
      );

      await expectLater(
        service.uploadCredentialEvidence(
          PlatformFile(
            name: 'credential.pdf',
            size: 4,
            bytes: Uint8List.fromList([37, 80, 68, 70]),
          ),
        ),
        throwsA(isA<Exception>()),
      );
      expect(auth.cleared, isTrue);
    });

    test('clears auth when requesting media stream access returns unauthorized',
        () async {
      final auth = _MediaAuth();
      final service = MediaService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, '/api/v1/media/media-123/access');
          return http.Response('not-json', 401);
        }),
      );

      await expectLater(
        service.resolveStreamAccess('media-123'),
        throwsA(isA<Exception>()),
      );
      expect(auth.cleared, isTrue);
    });
  });
}
