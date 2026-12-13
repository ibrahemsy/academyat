import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class StudentOrdersPage extends StatefulWidget {
  const StudentOrdersPage({super.key});

  @override
  State<StudentOrdersPage> createState() => _StudentOrdersPageState();
}

class _StudentOrdersPageState extends State<StudentOrdersPage> {
  final _auth = AuthService();
  final List<_LocalOrder> _localOrders = [];
  final Map<String, String> _statuses = {};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _offset = 0;
  static const int _pageSize = 50;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _offset = 0;
      _error = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول أولاً.');
      }
      if (!mounted) return;

      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/orders').replace(
          queryParameters: {'limit': '$_pageSize', 'offset': '0'},
        ),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل طلباتك (HTTP ${response.statusCode}).');
      }

      final orders = <_LocalOrder>[];
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        final list = decoded is List
            ? decoded
            : (decoded is Map ? decoded['orders'] as List? ?? const [] : const []);
        _hasMore = decoded is Map && decoded['hasMore'] == true;
        _offset = list.length;
        for (final item in list.whereType<Map>()) {
          orders.add(_LocalOrder(
            orderId: item['orderId']?.toString() ?? item['id']?.toString() ?? '',
            academyId: item['academyId']?.toString() ?? '',
            courseId: item['courseId']?.toString() ?? '',
            status: item['status']?.toString() ?? 'unknown',
          ));
        }
      }

      if (!mounted) return;
      setState(() {
        _localOrders
          ..clear()
          ..addAll(orders.where((o) => o.orderId.isNotEmpty));
        for (final o in _localOrders) {
          _statuses[o.orderId] = o.status;
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (!mounted) return;

      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/orders').replace(
          queryParameters: {
            'limit': '$_pageSize',
            'offset': '$_offset',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل بقية الطلبات (HTTP ${response.statusCode}).');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final list = decoded is List
          ? decoded
          : (decoded is Map ? decoded['orders'] as List? ?? const [] : const []);
      final nextOrders = <_LocalOrder>[];
      for (final item in list.whereType<Map>()) {
        nextOrders.add(_LocalOrder(
          orderId: item['orderId']?.toString() ?? item['id']?.toString() ?? '',
          academyId: item['academyId']?.toString() ?? '',
          courseId: item['courseId']?.toString() ?? '',
          status: item['status']?.toString() ?? 'unknown',
        ));
      }
      if (!mounted) return;
      setState(() {
        final knownIds = _localOrders.map((order) => order.orderId).toSet();
        for (final order in nextOrders) {
          if (order.orderId.isEmpty || !knownIds.add(order.orderId)) continue;
          _localOrders.add(order);
          _statuses[order.orderId] = order.status;
        }
        _offset += list.length;
        _hasMore = decoded is Map && decoded['hasMore'] == true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _refreshOrder(String orderId) async {
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) return;
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/orders/${Uri.encodeComponent(orderId)}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map && mounted) {
        setState(() {
          _statuses[orderId] = body['status']?.toString() ?? 'unknown';
        });
      }
    } catch (_) {}
  }

  String _statusLabel(String status) => switch (status) {
        'pending_manual_review' => 'قيد مراجعة الأكاديمية',
        'paid' => 'مدفوع / معتمد',
        'failed' => 'مرفوض',
        'cancelled' => 'ملغى',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('طلباتي / المدفوعات'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                            );
                            _load();
                          },
                          child: const Text('تسجيل الدخول'),
                        ),
                      ],
                    ),
                  )
                : _localOrders.isEmpty
                    ? const Center(child: Text('لا توجد طلبات دفع مسجلة بعد.'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _localOrders.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, i) {
                          if (i == _localOrders.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Center(
                                child: OutlinedButton.icon(
                                  onPressed: _loadingMore ? null : _loadMore,
                                  icon: _loadingMore
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Icon(Icons.expand_more),
                                  label: Text(_loadingMore ? 'جارٍ التحميل...' : 'تحميل المزيد'),
                                ),
                              ),
                            );
                          }
                          final o = _localOrders[i];
                          final status = _statuses[o.orderId] ?? o.status;
                          return Card(
                            child: ListTile(
                              title: Text('طلب ${o.orderId}'),
                              subtitle: Text('${o.academyId} / ${o.courseId}\n${_statusLabel(status)}'),
                              isThreeLine: true,
                              trailing: IconButton(
                                icon: const Icon(Icons.sync),
                                tooltip: 'تحديث الحالة',
                                onPressed: () => _refreshOrder(o.orderId),
                              ),
                            ),
                          );
                        },
                      ),
      ),
    );
  }
}

class _LocalOrder {
  _LocalOrder({
    required this.orderId,
    required this.academyId,
    required this.courseId,
    required this.status,
  });
  final String orderId;
  final String academyId;
  final String courseId;
  final String status;
}
