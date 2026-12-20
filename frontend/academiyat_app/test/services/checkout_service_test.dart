import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../lib/services/auth_service.dart';
import '../../lib/services/checkout_service.dart';

class _CheckoutAuth extends AuthService {
  _CheckoutAuth() : super(baseUrl: 'https://api.example.test');

  bool cleared = false;

  @override
  Future<String?> ensureAccessToken() async => 'valid-access-token';

  @override
  Future<void> clearToken() async => cleared = true;
}

class _CheckoutStore {
  final Map<String, String> values = {};

  Future<String?> read(String key) async => values[key];

  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  Future<void> delete(String key) async {
    values.remove(key);
  }
}

http.Response _orderResponse({int statusCode = 201}) => http.Response(
      jsonEncode({
        'orderId': '123e4567-e89b-42d3-a456-426614174000',
        'status': 'pending_manual_review',
        'paymentMethod': 'sham_cash',
        'currencyCode': 'SYP',
        'subtotalMinor': 10000,
        'discountMinor': 0,
        'totalMinor': 10000,
        'replayed': false,
        'enrollmentCreated': false,
      }),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('CheckoutService manual payment submission', () {
    test('coalesces identical concurrent submissions into one HTTP request',
        () async {
      final response = Completer<http.Response>();
      var requestCount = 0;
      final store = _CheckoutStore();
      final auth = _CheckoutAuth();
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((request) async {
          requestCount++;
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/learning/checkout/manual');
          expect(request.headers['Idempotency-Key'], isNotEmpty);
          expect(jsonDecode(request.body), {
            'academyId': 'academy-1',
            'courseId': 'course-1',
            'paymentMethod': 'sham_cash',
            'evidenceReference': 'TRANSFER-123',
          });
          return response.future;
        }),
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      final first = service.requestManualPayment(
        academyId: ' academy-1 ',
        courseId: ' course-1 ',
        method: 'sham_cash',
        evidence: 'TRANSFER-123',
      );
      final second = service.requestManualPayment(
        academyId: 'academy-1',
        courseId: 'course-1',
        method: 'sham_cash',
        evidence: 'TRANSFER-123',
      );
      expect(identical(first, second), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(requestCount, 1);

      response.complete(_orderResponse());
      expect(await first, containsPair('status', 'pending_manual_review'));
      expect(await second, containsPair('status', 'pending_manual_review'));
      expect(requestCount, 1);
      expect(store.values, isEmpty);
    });

    test('rejects a different payment payload while the course request is in flight',
        () async {
      final response = Completer<http.Response>();
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: MockClient((_) => response.future),
        readStoredValue: (_) async => null,
        writeStoredValue: (_, __) async {},
        deleteStoredValue: (_) async {},
      );

      final first = service.requestManualPayment(
        academyId: 'academy-1',
        courseId: 'course-1',
        method: 'sham_cash',
        evidence: 'TRANSFER-123',
      );
      await Future<void>.delayed(Duration.zero);
      await expectLater(
        service.requestManualPayment(
          academyId: 'academy-1',
          courseId: 'course-1',
          method: 'sham_cash',
          evidence: 'TRANSFER-456',
        ),
        throwsException,
      );
      response.complete(_orderResponse());
      await first;
    });

    test('reuses the persisted idempotency key after an ambiguous server response',
        () async {
      final store = _CheckoutStore();
      final keys = <String?>[];
      var attempt = 0;
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: MockClient((request) async {
          attempt++;
          keys.add(request.headers['Idempotency-Key']);
          return attempt == 1
              ? http.Response(
                  jsonEncode({'title': 'temporarily unavailable'}),
                  503,
                  headers: {'content-type': 'application/json'},
                )
              : _orderResponse();
        }),
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      final arguments = {
        'academyId': 'academy-1',
        'courseId': 'course-1',
        'method': 'sham_cash',
        'evidence': 'TRANSFER-123',
      };
      await expectLater(
        service.requestManualPayment(
          academyId: arguments['academyId']!,
          courseId: arguments['courseId']!,
          method: arguments['method']!,
          evidence: arguments['evidence']!,
        ),
        throwsException,
      );
      expect(store.values, hasLength(1));

      await service.requestManualPayment(
        academyId: arguments['academyId']!,
        courseId: arguments['courseId']!,
        method: arguments['method']!,
        evidence: arguments['evidence']!,
      );
      expect(keys, hasLength(2));
      expect(keys.first, isNotEmpty);
      expect(keys[1], keys.first);
      expect(store.values, isEmpty);
    });

    test('clears the local auth session when checkout returns unauthorized',
        () async {
      final auth = _CheckoutAuth();
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => http.Response('not-json', 401)),
        readStoredValue: (_) async => null,
        writeStoredValue: (_, __) async {},
        deleteStoredValue: (_) async {},
      );

      await expectLater(
        service.requestManualPayment(
          academyId: 'academy-1',
          courseId: 'course-1',
          method: 'sham_cash',
          evidence: 'TRANSFER-123',
        ),
        throwsException,
      );
      expect(auth.cleared, isTrue);
    });
  });

  group('CheckoutService wallet checkout', () {
    const successPayload = {
      'orderId': '123e4567-e89b-42d3-a456-426614174000',
      'enrollmentId': '223e4567-e89b-42d3-a456-426614174000',
      'status': 'paid',
      'paymentMethod': 'wallet',
      'currencyCode': 'USD',
      'balanceAfterMinor': 5000,
      'replayed': false,
      'enrollmentCreated': true,
    };

    test('submits wallet checkout and validates the paid enrollment response',
        () async {
      final store = _CheckoutStore();
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/learning/checkout/wallet');
        expect(request.headers['Authorization'], 'Bearer valid-access-token');
        expect(request.headers['Idempotency-Key'], isNotEmpty);
        expect(jsonDecode(request.body), {
          'academyId': 'academy-1',
          'courseId': 'course-1',
        });
        return http.Response(
          jsonEncode(successPayload),
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: client,
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      final result = await service.requestWalletCheckout(
        academyId: ' academy-1 ',
        courseId: ' course-1 ',
      );

      expect(result['orderId'], successPayload['orderId']);
      expect(result['enrollmentId'], successPayload['enrollmentId']);
      expect(result['balanceAfterMinor'], 5000);
      expect(store.values, isEmpty);
      client.close();
    });

    test('reuses the persisted key after an ambiguous response and app restart',
        () async {
      final store = _CheckoutStore();
      String? firstKey;
      final firstClient = MockClient((request) async {
        firstKey = request.headers['Idempotency-Key'];
        return http.Response(
          jsonEncode({'title': 'temporarily unavailable'}),
          503,
          headers: {'content-type': 'application/json'},
        );
      });
      final firstService = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: firstClient,
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      await expectLater(
        firstService.requestWalletCheckout(
          academyId: 'academy-1',
          courseId: 'course-1',
        ),
        throwsException,
      );
      expect(firstKey, isNotEmpty);
      expect(store.values, hasLength(1));
      firstClient.close();

      String? retryKey;
      final retryClient = MockClient((request) async {
        retryKey = request.headers['Idempotency-Key'];
        return http.Response(
          jsonEncode({...successPayload, 'replayed': true}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final retryService = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: retryClient,
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      final result = await retryService.requestWalletCheckout(
        academyId: 'academy-1',
        courseId: 'course-1',
      );

      expect(retryKey, firstKey);
      expect(result['replayed'], isTrue);
      expect(store.values, isEmpty);
      retryClient.close();
    });

    test('does not clear the retry key when server response is incomplete',
        () async {
      final store = _CheckoutStore();
      final service = CheckoutService(
        baseUrl: 'https://api.example.test',
        auth: _CheckoutAuth(),
        client: MockClient((_) async => http.Response(
          jsonEncode({
            'orderId': 'not-a-uuid',
            'enrollmentId': 'not-a-uuid',
            'status': 'paid',
            'paymentMethod': 'wallet',
            'currencyCode': 'USD',
            'balanceAfterMinor': 0,
            'enrollmentCreated': true,
          }),
          200,
          headers: {'content-type': 'application/json'},
        )),
        readStoredValue: store.read,
        writeStoredValue: store.write,
        deleteStoredValue: store.delete,
      );

      await expectLater(
        service.requestWalletCheckout(
          academyId: 'academy-1',
          courseId: 'course-1',
        ),
        throwsA(isA<FormatException>()),
      );
      expect(store.values, hasLength(1));
    });
  });

}
