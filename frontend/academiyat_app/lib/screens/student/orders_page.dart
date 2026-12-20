import 'package:flutter/material.dart';
import '../../services/orders_service.dart';
import '../auth/auth_page.dart';

class StudentOrdersPage extends StatefulWidget {
  const StudentOrdersPage({this.loadOrdersPage, this.loadOrder, super.key});

  /// Optional data sources for deterministic preview and widget testing.
  final Future<({List<Map<String, dynamic>> orders, bool hasMore})> Function({required int limit, required int offset})? loadOrdersPage;
  final Future<Map<String, dynamic>> Function(String orderId)? loadOrder;

  @override
  State<StudentOrdersPage> createState() => _StudentOrdersPageState();
}

class _StudentOrdersPageState extends State<StudentOrdersPage> {
  final _ordersService = OrdersService();
  final List<_LocalOrder> _orders = [];
  final Map<String, String> _statuses = {};
  final Set<String> _refreshingOrderIds = {};
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _offset = 0;
  int _loadGeneration = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  _LocalOrder _parseOrder(Map<String, dynamic> item) {
    final orderId = item['orderId'] is String
        ? (item['orderId'] as String).trim()
        : '';
    final fallbackId = item['id'] is String ? (item['id'] as String).trim() : '';
    final id = orderId.isNotEmpty ? orderId : fallbackId;
    final academyId = item['academyId'] is String
        ? (item['academyId'] as String).trim()
        : '';
    final courseId = item['courseId'] is String
        ? (item['courseId'] as String).trim()
        : '';
    final unsafeIdentity = RegExp(r'[\x00-\x1F\x7F]');
    if (id.isEmpty ||
        id.length > 128 ||
        unsafeIdentity.hasMatch(id) ||
        academyId.isEmpty ||
        academyId.length > 128 ||
        unsafeIdentity.hasMatch(academyId) ||
        courseId.isEmpty ||
        courseId.length > 128 ||
        unsafeIdentity.hasMatch(courseId)) {
      throw const FormatException(
        'يتضمن سجل الطلب رقماً أو هوية أكاديمية أو دورة غير صالحة.',
      );
    }
    const allowedStatuses = {
      'pending_payment',
      'pending_manual_review',
      'paid',
      'failed',
      'cancelled',
      'partially_refunded',
      'refunded',
    };
    final status = item['status'];
    if (status is! String || !allowedStatuses.contains(status)) {
      throw const FormatException('يتضمن سجل الطلب حالة غير معروفة أو غير صالحة.');
    }
    final rawCourseTitle = item['courseTitle'];
    final courseTitle = rawCourseTitle is String &&
            rawCourseTitle.length <= 300 &&
            !unsafeIdentity.hasMatch(rawCourseTitle)
        ? rawCourseTitle.trim()
        : '';
    final rawPaymentMethod = item['paymentMethod'];
    final paymentMethod = rawPaymentMethod is String &&
            rawPaymentMethod.length <= 64 &&
            !unsafeIdentity.hasMatch(rawPaymentMethod)
        ? rawPaymentMethod.trim()
        : '';
    final rawCreatedAt = item['createdAt'];
    final createdAt = rawCreatedAt is String
        ? DateTime.tryParse(rawCreatedAt)
        : null;
    return _LocalOrder(
      orderId: id,
      academyId: academyId,
      courseId: courseId,
      courseTitle: courseTitle.isEmpty ? courseId : courseTitle,
      paymentMethod: paymentMethod,
      createdAt: createdAt,
      status: status,
    );
  }

  Future<({List<Map<String, dynamic>> orders, bool hasMore})> _fetchPage({required int limit, required int offset}) =>
      widget.loadOrdersPage?.call(limit: limit, offset: offset) ??
      _ordersService.listMyOrdersPage(limit: limit, offset: offset);

  Future<Map<String, dynamic>> _fetchOrder(String orderId) =>
      widget.loadOrder?.call(orderId) ?? _ordersService.getOrder(orderId);

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _hasMore = false;
      _offset = 0;
      _error = null;
    });
    try {
      final page = await _fetchPage(limit: _pageSize, offset: 0);
      final orders = page.orders.map(_parseOrder).toList();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _orders
          ..clear()
          ..addAll(orders);
        _statuses
          ..clear()
          ..addEntries(orders.map((order) => MapEntry(order.orderId, order.status)));
        _offset = page.orders.length;
        _hasMore = page.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _loading) return;
    final generation = _loadGeneration;
    final requestedOffset = _offset;
    setState(() => _loadingMore = true);
    try {
      final page = await _fetchPage(limit: _pageSize, offset: requestedOffset);
      final nextOrders = page.orders.map(_parseOrder).toList();
      if (!mounted || generation != _loadGeneration || requestedOffset != _offset) return;
      setState(() {
        final knownIds = _orders.map((order) => order.orderId).toSet();
        for (final order in nextOrders) {
          if (!knownIds.add(order.orderId)) continue;
          _orders.add(order);
          _statuses[order.orderId] = order.status;
        }
        _offset += page.orders.length;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _refreshOrder(String orderId) async {
    if (!_refreshingOrderIds.add(orderId)) return;
    if (mounted) setState(() {});
    try {
      _LocalOrder? localOrder;
      for (final order in _orders) {
        if (order.orderId == orderId) {
          localOrder = order;
          break;
        }
      }
      if (localOrder == null) {
        throw const FormatException('لم يعد الطلب موجوداً في القائمة؛ حدّث سجل الطلبات أولاً.');
      }
      final body = await _fetchOrder(orderId);
      final responseAcademyId = body['academyId'];
      final responseCourseId = body['courseId'];
      if (responseAcademyId is! String ||
          responseCourseId is! String ||
          responseAcademyId.trim().isEmpty ||
          responseCourseId.trim().isEmpty ||
          responseAcademyId.trim() != localOrder.academyId ||
          responseCourseId.trim() != localOrder.courseId) {
        throw const FormatException(
          'استجابة تحديث الطلب لا تحتوي هوية أكاديمية ودورة مطابقة؛ لم نغيّر الحالة.',
        );
      }
      const allowedStatuses = {
        'pending_payment',
        'pending_manual_review',
        'paid',
        'failed',
        'cancelled',
        'partially_refunded',
        'refunded',
      };
      final refreshedStatus = body['status'];
      if (refreshedStatus is! String ||
          !allowedStatuses.contains(refreshedStatus)) {
        throw const FormatException(
          'أعاد الخادم حالة طلب غير معروفة؛ لم نغيّر الحالة المعروضة.',
        );
      }
      if (mounted) {
        setState(() {
          _statuses[orderId] = refreshedStatus;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      _refreshingOrderIds.remove(orderId);
      if (mounted) setState(() {});
    }
  }

  String _statusLabel(String status) => switch (status) {
        'pending_payment' => 'بانتظار الدفع',
        'pending_manual_review' => 'قيد مراجعة الأكاديمية',
        'paid' => 'مدفوع / معتمد',
        'failed' => 'مرفوض',
        'cancelled' => 'ملغى',
        'partially_refunded' => 'مسترد جزئياً',
        'refunded' => 'مسترد بالكامل',
        _ => 'حالة الطلب: $status',
      };

  String _paymentMethodLabel(String method) => switch (method) {
        'in_person' => 'دفع حضوري',
        'sham_cash' => 'شام كاش',
        _ => method.isEmpty ? 'غير محددة' : method,
      };

  String _dateLabel(DateTime? date) {
    if (date == null) return 'التاريخ غير متاح';
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('طلباتي / المدفوعات'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        body: _loading && _orders.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _orders.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: _load,
                                child: const Text('إعادة المحاولة'),
                              ),
                              if (_error!.contains('سجّل الدخول') ||
                                  _error!.contains('انتهت الجلسة'))
                                FilledButton(
                                  onPressed: _openLogin,
                                  child: const Text('تسجيل الدخول'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : _orders.isEmpty
                    ? const Center(child: Text('لا توجد طلبات دفع مسجلة بعد.'))
                    : Column(
                        children: [
                          if (_error != null)
                            MaterialBanner(
                              content: Text(_error!),
                              actions: [
                                TextButton(
                                  onPressed: () => setState(() => _error = null),
                                  child: const Text('إخفاء'),
                                ),
                              ],
                            ),
                          Expanded(
                            child: ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: _orders.length + (_hasMore ? 1 : 0),
                              itemBuilder: (context, index) {
                                if (index == _orders.length) {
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
                                final order = _orders[index];
                                final status = _statuses[order.orderId] ?? order.status;
                                return Card(
                                  elevation: 0,
                                  color: Colors.white,
                                  margin: const EdgeInsets.only(bottom: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: const BorderSide(color: Color(0xFFE5EAF1)),
                                  ),
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                    leading: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEAF1FB),
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                      child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF2457A7)),
                                    ),
                                    title: Text('طلب ${order.orderId}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    subtitle: Padding(
                                      padding: const EdgeInsets.only(top: 5),
                                      child: Text(
                                        '${order.courseTitle}\n${_paymentMethodLabel(order.paymentMethod)} • ${_dateLabel(order.createdAt)}\n${_statusLabel(status)}',
                                      ),
                                    ),
                                    isThreeLine: true,
                                    trailing: IconButton(
                                      icon: _refreshingOrderIds.contains(order.orderId)
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.sync),
                                      tooltip: 'تحديث الحالة',
                                      onPressed: _refreshingOrderIds.contains(order.orderId)
                                          ? null
                                          : () => _refreshOrder(order.orderId),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }
}

class _LocalOrder {
  const _LocalOrder({
    required this.orderId,
    required this.academyId,
    required this.courseId,
    required this.courseTitle,
    required this.paymentMethod,
    required this.createdAt,
    required this.status,
  });

  final String orderId;
  final String academyId;
  final String courseId;
  final String courseTitle;
  final String paymentMethod;
  final DateTime? createdAt;
  final String status;
}
