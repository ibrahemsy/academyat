import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../lib/services/auth_service.dart';
import '../../lib/services/orders_service.dart';

class _TestAuthService extends AuthService {
  @override
  Future<String?> ensureAccessToken() async => 'test-access-token';
}

class _TrackingAuthService extends AuthService {
  int tokenCalls = 0;
  int clearCalls = 0;

  @override
  Future<String?> ensureAccessToken() async {
    tokenCalls++;
    return 'test-access-token';
  }

  @override
  Future<void> clearToken() async {
    clearCalls++;
  }
}

http.Response _json(Object body, {int statusCode = 200}) => http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('OrdersService pagination', () {
    test('clears expired session when learner order page returns unauthorized', () async {
      final auth = _TrackingAuthService();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => _json({'error': 'unauthorized'}, statusCode: 401)),
      );

      await expectLater(
        service.listMyOrdersPage(),
        throwsA(isA<Exception>()),
      );
      expect(auth.clearCalls, 1);
    });


    test('clears expired session when full learner history returns unauthorized', () async {
      final auth = _TrackingAuthService();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => _json({'error': 'unauthorized'}, statusCode: 401)),
      );

      await expectLater(
        service.listMyOrders(),
        throwsA(isA<Exception>()),
      );
      expect(auth.clearCalls, 1);
    });

    test('clears expired session when learner order detail returns unauthorized', () async {
      final auth = _TrackingAuthService();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => _json({'error': 'unauthorized'}, statusCode: 401)),
      );

      await expectLater(
        service.getOrder('11111111-1111-4111-8111-111111111111'),
        throwsA(isA<Exception>()),
      );
      expect(auth.clearCalls, 1);
    });

    test('clears expired session when academy order queue returns unauthorized', () async {
      final auth = _TrackingAuthService();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => _json({'error': 'unauthorized'}, statusCode: 401)),
      );

      await expectLater(
        service.listAcademyPendingOrders('academy-1'),
        throwsA(isA<Exception>()),
      );
      expect(auth.clearCalls, 1);
    });

  group('OrdersService paged learner history', () {
    test('returns the requested page and continuation flag', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/learning/orders');
        expect(request.url.queryParameters, {'limit': '25', 'offset': '50'});
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        return _json({
          'orders': [
            {'orderId': 'order-51', 'status': 'paid'},
          ],
          'hasMore': true,
        });
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      final page = await service.listMyOrdersPage(limit: 25, offset: 50);

      expect(page.orders.single['orderId'], 'order-51');
      expect(page.hasMore, isTrue);
    });

    test('rejects malformed learner order rows', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'orders': [{'orderId': 'order-1'}, 'invalid-row'],
          'hasMore': false,
        })),
      );

      await expectLater(
        service.listMyOrdersPage(),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects missing continuation metadata', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'orders': <Object>[],
        })),
      );

      await expectLater(
        service.listMyOrdersPage(),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an empty page that claims more orders exist', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'orders': <Object>[],
          'hasMore': true,
        })),
      );

      await expectLater(
        service.listMyOrdersPage(),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects invalid pagination bounds before making a request', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({'orders': [], 'hasMore': false});
        }),
      );

      await expectLater(
        service.listMyOrdersPage(limit: 101),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });
  });

    test('loads every learner order page using the returned page length', () async {
      final requestedOffsets = <String?>[];
      final client = MockClient((request) async {
        requestedOffsets.add(request.url.queryParameters['offset']);
        if (request.url.queryParameters['offset'] == '0') {
          return _json({
            'orders': [
              {'id': 'order-1'},
              {'id': 'order-2'},
            ],
            'hasMore': true,
          });
        }
        return _json({
          'orders': [
            {'id': 'order-3'},
          ],
          'hasMore': false,
        });
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      final orders = await service.listMyOrders();

      expect(orders.map((order) => order['id']).toList(),
          ['order-1', 'order-2', 'order-3']);
      expect(requestedOffsets, ['0', '2']);
    });

    test('rejects malformed learner rows instead of silently dropping them', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': [
                {'id': 'order-1'},
                'not-an-order',
              ],
              'hasMore': false,
            })),
      );

      await expectLater(service.listMyOrders(), throwsA(isA<FormatException>()));
    });

    test('rejects a learner page that claims more data but is empty', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': <Object>[],
              'hasMore': true,
            })),
      );

      await expectLater(service.listMyOrders(), throwsA(isA<FormatException>()));
    });

    test('rejects missing or non-boolean learner hasMore', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': <Object>[],
            })),
      );

      await expectLater(service.listMyOrders(), throwsA(isA<FormatException>()));
    });

    test('rejects blank or unsafe academy identifiers before networking', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({'orders': <Object>[], 'hasMore': false});
        }),
      );

      await expectLater(
        service.listAcademyPendingOrders('   '),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        service.listAcademyPendingOrders('academy-1\n'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        service.listAcademyPendingOrders('academy-1\u0001'),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });

    test('loads all academy pending-order pages and preserves filters', () async {
      final requestedOffsets = <String?>[];
      final client = MockClient((request) async {
        expect(request.url.queryParameters['status'], 'pending_manual_review');
        expect(request.url.queryParameters['limit'], '100');
        requestedOffsets.add(request.url.queryParameters['offset']);
        if (request.url.queryParameters['offset'] == '0') {
          return _json({
            'orders': [
              {'id': 'pending-1'},
              {'id': 'pending-2'},
            ],
            'hasMore': true,
          });
        }
        return _json({
          'orders': [
            {'id': 'pending-3'},
          ],
          'hasMore': false,
        });
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      final orders = await service.listAcademyPendingOrders('academy-1');

      expect(orders.map((order) => order['id']).toList(),
          ['pending-1', 'pending-2', 'pending-3']);
      expect(requestedOffsets, ['0', '2']);
    });

    test('loads an individual learner-owned order', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/learning/orders/11111111-1111-4111-8111-111111111111');
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        return _json({'id': '11111111-1111-4111-8111-111111111111', 'status': 'pending_manual_review'});
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      final order = await service.getOrder('11111111-1111-4111-8111-111111111111');

      expect(order['id'], '11111111-1111-4111-8111-111111111111');
      expect(order['status'], 'pending_manual_review');
    });

    test('trims learner order identifiers before requesting and validating', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/learning/orders/11111111-1111-4111-8111-111111111111');
          return _json({'orderId': '11111111-1111-4111-8111-111111111111', 'status': 'paid'});
        }),
      );

      final order = await service.getOrder('  11111111-1111-4111-8111-111111111111  ');
      expect(order['status'], 'paid');
    });

    test('rejects non-UUID learner order identifiers before networking', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({'orderId': 'order-123', 'status': 'paid'});
        }),
      );

      await expectLater(
        service.getOrder('order-123'),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });

    test('rejects blank or unsafe learner order identifiers before networking', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({'orderId': '11111111-1111-4111-8111-111111111111', 'status': 'paid'});
        }),
      );

      await expectLater(service.getOrder('   '), throwsA(isA<ArgumentError>()));
      await expectLater(service.getOrder('11111111-1111-4111-8111-111111111111\n'), throwsA(isA<ArgumentError>()));
      await expectLater(service.getOrder('11111111-1111-4111-8111-111111111111\u0001'), throwsA(isA<ArgumentError>()));
      expect(requested, isFalse);
    });

    test('rejects an order response whose identifier does not match the request', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async =>
            _json({'orderId': '22222222-2222-4222-8222-222222222222', 'status': 'paid'})),
      );

      await expectLater(
        service.getOrder('11111111-1111-4111-8111-111111111111'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an order response with an unknown lifecycle status', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'id': '11111111-1111-4111-8111-111111111111',
          'status': 'awaiting_magic',
        })),
      );

      await expectLater(
        service.getOrder('11111111-1111-4111-8111-111111111111'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects an order response without identity or valid status', () async {
      final missingIdentity = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({'status': 'paid'})),
      );
      final missingStatus = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({'id': '11111111-1111-4111-8111-111111111111', 'status': ' '})),
      );

      await expectLater(
        missingIdentity.getOrder('11111111-1111-4111-8111-111111111111'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        missingStatus.getOrder('11111111-1111-4111-8111-111111111111'),
        throwsA(isA<FormatException>()),
      );
    });

    test('submits an academy manual-review decision through the injected client', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.path,
          '/api/v1/admin/academies/academy-1/orders/11111111-1111-4111-8111-111111111111/manual-review',
        );
        expect(request.headers['Authorization'], 'Bearer test-access-token');
        expect(jsonDecode(request.body), {
          'decision': 'approve',
          'note': 'Evidence verified',
        });
        return _json({'orderId': '11111111-1111-4111-8111-111111111111', 'status': 'paid', 'enrollmentCreated': true});
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      await service.reviewOrder(
        academyId: 'academy-1',
        orderId: '11111111-1111-4111-8111-111111111111',
        decision: 'approve',
        note: 'Evidence verified',
      );
    });

    test('uses a prevalidated access token without starting another auth wait', () async {
      final auth = _TrackingAuthService();
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer page-token');
        return _json({
          'orderId': '11111111-1111-4111-8111-111111111111',
          'status': 'paid',
        });
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: client,
      );

      await service.reviewOrder(
        academyId: 'academy-1',
        orderId: '11111111-1111-4111-8111-111111111111',
        decision: 'approve',
        accessToken: 'page-token',
      );

      expect(auth.tokenCalls, 0);
      expect(auth.clearCalls, 0);
    });

    test('clears the expired session when manual review returns unauthorized', () async {
      final auth = _TrackingAuthService();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: auth,
        client: MockClient((_) async => _json({'code': 'unauthorized'}, statusCode: 401)),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'approve',
        ),
        throwsA(isA<Exception>()),
      );
      expect(auth.tokenCalls, 1);
      expect(auth.clearCalls, 1);
    });

    test('normalizes academy and order identifiers before manual review', () async {
      final client = MockClient((request) async {
        expect(
          request.url.path,
          '/api/v1/admin/academies/academy-1/orders/11111111-1111-4111-8111-111111111111/manual-review',
        );
        return _json({'orderId': '11111111-1111-4111-8111-111111111111', 'status': 'failed'});
      });
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: client,
      );

      await service.reviewOrder(
        academyId: ' academy-1 ',
        orderId: ' 11111111-1111-4111-8111-111111111111 ',
        decision: 'reject',
      );
    });

    test('rejects a manual-review response for a different order', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'orderId': '33333333-3333-4333-8333-333333333333',
          'status': 'paid',
        })),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'approve',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects non-string order identifiers in manual-review responses', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
          'orderId': 111,
          'status': 'paid',
        })),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'approve',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects unsupported review decisions before making a request', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({'orderId': '11111111-1111-4111-8111-111111111111', 'status': 'paid'});
        }),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'refund',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });

    test('accepts notes up to 1000 Unicode code points, including supplementary characters', () async {
      final note = List.filled(600, '😀').join();
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((request) async {
          expect((jsonDecode(request.body) as Map)['note'], note);
          return _json({
            'orderId': '11111111-1111-4111-8111-111111111111',
            'status': 'paid',
          });
        }),
      );

      await service.reviewOrder(
        academyId: 'academy-1',
        orderId: '11111111-1111-4111-8111-111111111111',
        decision: 'approve',
        note: note,
      );
    });

    test('rejects manual-review notes exceeding 1000 Unicode code points', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({
            'orderId': '11111111-1111-4111-8111-111111111111',
            'status': 'paid',
          });
        }),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'approve',
          note: List.filled(1001, '😀').join(),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });

    test('rejects unpaired UTF-16 surrogates in review notes before request', () async {
      for (final codeUnit in [0xD800, 0xDC00]) {
        var requested = false;
        final service = OrdersService(
          baseUrl: 'https://api.example.test',
          auth: _TestAuthService(),
          client: MockClient((_) async {
            requested = true;
            return _json({
              'orderId': '11111111-1111-4111-8111-111111111111',
              'status': 'paid',
            });
          }),
        );

        await expectLater(
          service.reviewOrder(
            academyId: 'academy-1',
            orderId: '11111111-1111-4111-8111-111111111111',
            decision: 'approve',
            note: String.fromCharCode(codeUnit),
          ),
          throwsA(isA<ArgumentError>()),
        );
        expect(requested, isFalse);
      }
    });

    test('rejects manual-review notes containing control characters before request', () async {
      var requested = false;
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async {
          requested = true;
          return _json({
            'orderId': '11111111-1111-4111-8111-111111111111',
            'status': 'paid',
          });
        }),
      );

      await expectLater(
        service.reviewOrder(
          academyId: 'academy-1',
          orderId: '11111111-1111-4111-8111-111111111111',
          decision: 'approve',
          note: 'verified\u0001evidence',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    });

    test('rejects academy pages that claim more data but are empty', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': <Object>[],
              'hasMore': true,
            })),
      );

      await expectLater(
        service.listAcademyPendingOrders('academy-1'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects missing or non-boolean academy hasMore', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': <Object>[],
              'hasMore': 'false',
            })),
      );

      await expectLater(
        service.listAcademyPendingOrders('academy-1'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects malformed academy order rows', () async {
      final service = OrdersService(
        baseUrl: 'https://api.example.test',
        auth: _TestAuthService(),
        client: MockClient((_) async => _json({
              'orders': [
                {'id': 'order-1'},
                42,
              ],
              'hasMore': false,
            })),
      );

      await expectLater(
        service.listAcademyPendingOrders('academy-1'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
