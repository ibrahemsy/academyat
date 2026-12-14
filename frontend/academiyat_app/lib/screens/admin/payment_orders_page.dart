import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../../services/orders_service.dart';
import '../auth/auth_page.dart';

class AcademyPaymentOrdersPage extends StatefulWidget {
  const AcademyPaymentOrdersPage({required this.academyId, super.key});

  final String academyId;

  @override
  State<AcademyPaymentOrdersPage> createState() => _AcademyPaymentOrdersPageState();
}

class _AcademyPaymentOrdersPageState extends State<AcademyPaymentOrdersPage> {
  final _auth = AuthService();
  late final OrdersService _ordersService;

  List<Map<String, dynamic>> _orders = [];
  int _offset = 0;
  int _loadGeneration = 0;
  bool _hasMore = false;
  static const int _pageSize = 50;
  bool _loading = true;
  String? _error;
  String? _savingOrderId;

  @override
  void initState() {
    super.initState();
    _ordersService = OrdersService();
    _loadOrders();
  }

  Future<String> _accessToken() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return token;
  }

  Future<void> _loadOrders({int? requestedOffset}) async {
    final academyId = widget.academyId.trim();
    if (academyId.isEmpty ||
        academyId.length > 128 ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(academyId)) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'معرّف الأكاديمية غير صالح.';
        });
      }
      return;
    }
    final pageOffset = requestedOffset ?? _offset;
    final generation = ++_loadGeneration;
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final token = await _accessToken();
      if (!mounted || generation != _loadGeneration) return;
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/orders',
      ).replace(queryParameters: {
        'status': 'pending_manual_review',
        'limit': '$_pageSize',
        'offset': '$pageOffset',
      });
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));

      if (!mounted || generation != _loadGeneration) return;

      if (response.statusCode == 401) {
        await _auth.clearToken();
        if (!mounted || generation != _loadGeneration) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AuthPage()),
        );
        if (!mounted || generation != _loadGeneration) return;
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }

      dynamic decoded;
      try {
        decoded = response.bodyBytes.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        if (response.statusCode == 200) {
          throw const FormatException('استجابة الخادم لقائمة الطلبات ليست JSON صالحاً.');
        }
        decoded = <String, dynamic>{};
      }

      if (response.statusCode != 200 || decoded is! Map || decoded['orders'] is! List) {
        final code = decoded is Map ? decoded['code']?.toString() : null;
        final message = switch (code) {
          'invalid_order_pagination' => 'معايير تقسيم قائمة الطلبات غير صالحة.',
          'invalid_order_status' => 'حالة الطلب المطلوبة غير مدعومة.',
          'database_unavailable' => 'قاعدة البيانات غير متاحة حالياً.',
          _ => switch (response.statusCode) {
              403 => 'هذه القائمة متاحة لمديري الأكاديمية المخوّلين فقط.',
              429 => 'طلبات كثيرة. انتظر قليلاً ثم أعد المحاولة.',
              >= 500 => 'عطل مؤقت في الخدمة.',
              _ => 'تعذر تحميل الطلبات (HTTP ${response.statusCode})',
            },
        };
        throw Exception(message);
      }

      final rawOrders = decoded['orders'] as List;
      final list = <Map<String, dynamic>>[];
      final orderIdPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
      );
      final unsafeText = RegExp(r'[\x00-\x1F\x7F]');
      for (final item in rawOrders) {
        if (item is! Map) {
          throw const FormatException('تحتوي استجابة طلبات الدفع على سجل غير صالح.');
        }
        final row = Map<String, dynamic>.from(item);
        final orderId = row['orderId'];
        final learnerEmail = row['learnerEmail'];
        final courseId = row['courseId'];
        final status = row['status'];
        final paymentMethod = row['paymentMethod'];
        final currencyCode = row['currencyCode'];
        final totalMinor = row['totalMinor'];
        final subtotalMinor = row['subtotalMinor'];
        final discountMinor = row['discountMinor'];
        final rawItems = row['items'];
        final createdAt = row['createdAt'];
        final evidence = row['evidenceReference'];
        if (orderId is! String ||
            !orderIdPattern.hasMatch(orderId) ||
            learnerEmail is! String ||
            learnerEmail.trim().isEmpty ||
            learnerEmail.length > 320 ||
            unsafeText.hasMatch(learnerEmail) ||
            courseId is! String ||
            courseId.trim().isEmpty ||
            courseId.length > 128 ||
            unsafeText.hasMatch(courseId) ||
            status != 'pending_manual_review' ||
            (paymentMethod != 'sham_cash' && paymentMethod != 'in_person') ||
            currencyCode is! String ||
            !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode) ||
            totalMinor is! int ||
            totalMinor < 0 ||
            subtotalMinor is! int ||
            subtotalMinor < 0 ||
            discountMinor is! int ||
            discountMinor < 0 ||
            rawItems is! List ||
            rawItems.isEmpty ||
            rawItems.any((item) =>
                item is! Map ||
                item['courseId'] is! String ||
                (item['courseId'] as String).trim().isEmpty ||
                (item['courseId'] as String).length > 128 ||
                unsafeText.hasMatch(item['courseId'] as String) ||
                item['courseTitle'] is! String ||
                (item['courseTitle'] as String).trim().isEmpty ||
                (item['courseTitle'] as String).length > 300 ||
                unsafeText.hasMatch(item['courseTitle'] as String)) ||
            createdAt is! String ||
            DateTime.tryParse(createdAt) == null ||
            (evidence != null &&
                (evidence is! String ||
                    evidence.length > 500 ||
                    unsafeText.hasMatch(evidence)))) {
          throw const FormatException(
            'يوجد طلب دفع يحتوي بيانات تعريف أو دفع غير صالحة.',
          );
        }
        list.add(row);
      }
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('استجابة طلبات الدفع لا تتضمن حالة متابعة الصفحات.');
      }
      final hasMore = decoded['hasMore'] as bool;
      if (hasMore && list.isEmpty) {
        throw const FormatException('تشير استجابة الدفع إلى صفحات إضافية دون إرجاع طلبات.');
      }

      if (mounted && generation == _loadGeneration) {
        setState(() {
          _orders = list;
          _offset = pageOffset;
          _hasMore = hasMore;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _reviewOrder(Map<String, dynamic> order, String decision) async {
    final orderId = order['orderId']?.toString() ?? '';
    if (orderId.isEmpty || _savingOrderId != null) return;

    final noteController = TextEditingController();
    final note = await showDialog<String?>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(decision == 'approve' ? 'اعتماد الدفع' : 'رفض طلب الدفع'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('رقم الطلب: $orderId'),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة المراجعة (اختيارية)',
                  border: OutlineInputBorder(),
                ),
              ),
              const Text('لا تعتمد الطلب إلا بعد التحقق الفعلي من استلام المبلغ.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, noteController.text.trim()),
              child: Text(decision == 'approve' ? 'تأكيد الاعتماد' : 'تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    noteController.dispose();
    if (note == null || !mounted) return;

    setState(() => _savingOrderId = orderId);
    try {
      await _ordersService.reviewOrder(
        academyId: widget.academyId,
        orderId: orderId,
        decision: decision,
        note: note,
      );
      await _loadOrders(requestedOffset: _offset);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _savingOrderId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('طلبات الدفع — ${widget.academyId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : () => _loadOrders(requestedOffset: _offset),
            ),
          ],
        ),
        body: _loading && _orders.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _orders.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => _loadOrders(), child: const Text('إعادة المحاولة')),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      if (_error != null)
                        MaterialBanner(
                          content: Text(_error!),
                          actions: [TextButton(onPressed: () => setState(() => _error = null), child: const Text('إخفاء'))],
                        ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: _orders.length,
                          itemBuilder: (context, index) {
                            final order = _orders[index];
                            final orderId = order['orderId']?.toString() ?? '—';
                            final courseId = order['courseId']?.toString() ?? '—';
                            final courseItems = order['items'] as List;
                            final courseLabels = courseItems
                                .map((item) => (item as Map)['courseTitle'] as String)
                                .join('، ');
                            final learnerEmail = order['learnerEmail']?.toString() ?? '—';
                            final method = order['paymentMethod'] == 'sham_cash'
                                ? 'شام كاش'
                                : order['paymentMethod'] == 'in_person'
                                    ? 'دفع حضوري'
                                    : '—';
                            final currencyCode = order['currencyCode']?.toString() ?? '';
                            final totalMinor = order['totalMinor'] as int? ?? 0;
                            final amountLabel = '$totalMinor $currencyCode (بوحدات العملة الصغرى)';
                            final subtotalMinor = order['subtotalMinor'] as int;
                            final discountMinor = order['discountMinor'] as int;
                            final createdAt = DateTime.parse(order['createdAt'] as String).toLocal();
                            final dateLabel = MaterialLocalizations.of(context).formatMediumDate(createdAt);
                            final timeLabel = MaterialLocalizations.of(context).formatTimeOfDay(
                              TimeOfDay.fromDateTime(createdAt),
                            );
                            final evidence = order['evidenceReference']?.toString() ?? '—';
                            final busy = _savingOrderId == orderId;
                            return Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: ListTile(
                                title: Text('طلب $orderId'),
                                subtitle: Text(
                                  'الطالب: $learnerEmail\n'
                                  'الدورات: $courseLabels\n'
                                  'طريقة الدفع: $method\n'
                                  'الإجمالي: $amountLabel\n'
                                  'المجموع قبل الحسم: $subtotalMinor $currencyCode\n'
                                  'الحسم: $discountMinor $currencyCode\n'
                                  'تاريخ الطلب: $dateLabel - $timeLabel\n'
                                  'مرجع الإثبات: $evidence',
                                ),
                                isThreeLine: false,
                                trailing: busy
                                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'اعتماد',
                                            icon: const Icon(Icons.check_circle_outline, color: Colors.green),
                                            onPressed: () => _reviewOrder(order, 'approve'),
                                          ),
                                          IconButton(
                                            tooltip: 'رفض',
                                            icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                                            onPressed: () => _reviewOrder(order, 'reject'),
                                          ),
                                        ],
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: _offset > 0 && !_loading
                                  ? () => _loadOrders(requestedOffset: (_offset - _pageSize).clamp(0, 1000000))
                                  : null,
                              child: const Text('السابق'),
                            ),
                            Text('من $_offset'),
                            TextButton(
                              onPressed: _hasMore && !_loading
                                  ? () => _loadOrders(requestedOffset: _offset + _pageSize)
                                  : null,
                              child: const Text('التالي'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
,
      );
      final unsafeText = RegExp(r'[\x00-\x1F\x7F]');
      for (final item in rawOrders) {
        if (item is! Map) {
          throw const FormatException('تحتوي استجابة طلبات الدفع على سجل غير صالح.');
        }
        final row = Map<String, dynamic>.from(item);
        final orderId = row['orderId'];
        final learnerEmail = row['learnerEmail'];
        final courseId = row['courseId'];
        final status = row['status'];
        final paymentMethod = row['paymentMethod'];
        final currencyCode = row['currencyCode'];
        final totalMinor = row['totalMinor'];
        final evidence = row['evidenceReference'];
        if (orderId is! String ||
            !orderIdPattern.hasMatch(orderId) ||
            learnerEmail is! String ||
            learnerEmail.trim().isEmpty ||
            learnerEmail.length > 320 ||
            unsafeText.hasMatch(learnerEmail) ||
            courseId is! String ||
            courseId.trim().isEmpty ||
            courseId.length > 128 ||
            unsafeText.hasMatch(courseId) ||
            status != 'pending_manual_review' ||
            (paymentMethod != 'sham_cash' && paymentMethod != 'in_person') ||
            currencyCode is! String ||
            !RegExp(r'^[A-Z]{3}
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('استجابة طلبات الدفع لا تتضمن حالة متابعة الصفحات.');
      }
      final hasMore = decoded['hasMore'] as bool;
      if (hasMore && list.isEmpty) {
        throw const FormatException('تشير استجابة الدفع إلى صفحات إضافية دون إرجاع طلبات.');
      }

      if (mounted && generation == _loadGeneration) {
        setState(() {
          _orders = list;
          _offset = pageOffset;
          _hasMore = hasMore;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _reviewOrder(Map<String, dynamic> order, String decision) async {
    final orderId = order['orderId']?.toString() ?? '';
    if (orderId.isEmpty || _savingOrderId != null) return;

    final noteController = TextEditingController();
    final note = await showDialog<String?>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(decision == 'approve' ? 'اعتماد الدفع' : 'رفض طلب الدفع'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('رقم الطلب: $orderId'),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة المراجعة (اختيارية)',
                  border: OutlineInputBorder(),
                ),
              ),
              const Text('لا تعتمد الطلب إلا بعد التحقق الفعلي من استلام المبلغ.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, noteController.text.trim()),
              child: Text(decision == 'approve' ? 'تأكيد الاعتماد' : 'تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    noteController.dispose();
    if (note == null || !mounted) return;

    setState(() => _savingOrderId = orderId);
    try {
      await _ordersService.reviewOrder(
        academyId: widget.academyId,
        orderId: orderId,
        decision: decision,
        note: note,
      );
      await _loadOrders(requestedOffset: _offset);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _savingOrderId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('طلبات الدفع — ${widget.academyId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : () => _loadOrders(requestedOffset: _offset),
            ),
          ],
        ),
        body: _loading && _orders.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _orders.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => _loadOrders(), child: const Text('إعادة المحاولة')),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      if (_error != null)
                        MaterialBanner(
                          content: Text(_error!),
                          actions: [TextButton(onPressed: () => setState(() => _error = null), child: const Text('إخفاء'))],
                        ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: _orders.length,
                          itemBuilder: (context, index) {
                            final order = _orders[index];
                            final orderId = order['orderId']?.toString() ?? '—';
                            final courseId = order['courseId']?.toString() ?? '—';
                            final method = order['paymentMethod']?.toString() ?? '—';
                            final evidence = order['evidenceReference']?.toString() ?? '—';
                            final busy = _savingOrderId == orderId;
                            return Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: ListTile(
                                title: Text('طلب $orderId'),
                                subtitle: Text('دورة: $courseId\nطريقة: $method\nمرجع: $evidence'),
                                isThreeLine: true,
                                trailing: busy
                                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'اعتماد',
                                            icon: const Icon(Icons.check_circle_outline, color: Colors.green),
                                            onPressed: () => _reviewOrder(order, 'approve'),
                                          ),
                                          IconButton(
                                            tooltip: 'رفض',
                                            icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                                            onPressed: () => _reviewOrder(order, 'reject'),
                                          ),
                                        ],
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: _offset > 0 && !_loading
                                  ? () => _loadOrders(requestedOffset: (_offset - _pageSize).clamp(0, 1000000))
                                  : null,
                              child: const Text('السابق'),
                            ),
                            Text('من $_offset'),
                            TextButton(
                              onPressed: _hasMore && !_loading
                                  ? () => _loadOrders(requestedOffset: _offset + _pageSize)
                                  : null,
                              child: const Text('التالي'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
).hasMatch(currencyCode) ||
            totalMinor is! int ||
            totalMinor < 0 ||
            (evidence != null &&
                (evidence is! String ||
                    evidence.length > 500 ||
                    unsafeText.hasMatch(evidence)))) {
          throw const FormatException(
            'يوجد طلب دفع يحتوي بيانات تعريف أو دفع غير صالحة.',
          );
        }
        list.add(row);
      }
      if (decoded['hasMore'] is! bool) {
        throw const FormatException('استجابة طلبات الدفع لا تتضمن حالة متابعة الصفحات.');
      }
      final hasMore = decoded['hasMore'] as bool;
      if (hasMore && list.isEmpty) {
        throw const FormatException('تشير استجابة الدفع إلى صفحات إضافية دون إرجاع طلبات.');
      }

      if (mounted && generation == _loadGeneration) {
        setState(() {
          _orders = list;
          _offset = pageOffset;
          _hasMore = hasMore;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _reviewOrder(Map<String, dynamic> order, String decision) async {
    final orderId = order['orderId']?.toString() ?? '';
    if (orderId.isEmpty || _savingOrderId != null) return;

    final noteController = TextEditingController();
    final note = await showDialog<String?>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(decision == 'approve' ? 'اعتماد الدفع' : 'رفض طلب الدفع'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('رقم الطلب: $orderId'),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة المراجعة (اختيارية)',
                  border: OutlineInputBorder(),
                ),
              ),
              const Text('لا تعتمد الطلب إلا بعد التحقق الفعلي من استلام المبلغ.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, noteController.text.trim()),
              child: Text(decision == 'approve' ? 'تأكيد الاعتماد' : 'تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    noteController.dispose();
    if (note == null || !mounted) return;

    setState(() => _savingOrderId = orderId);
    try {
      await _ordersService.reviewOrder(
        academyId: widget.academyId,
        orderId: orderId,
        decision: decision,
        note: note,
      );
      await _loadOrders(requestedOffset: _offset);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _savingOrderId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('طلبات الدفع — ${widget.academyId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : () => _loadOrders(requestedOffset: _offset),
            ),
          ],
        ),
        body: _loading && _orders.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _orders.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => _loadOrders(), child: const Text('إعادة المحاولة')),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      if (_error != null)
                        MaterialBanner(
                          content: Text(_error!),
                          actions: [TextButton(onPressed: () => setState(() => _error = null), child: const Text('إخفاء'))],
                        ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: _orders.length,
                          itemBuilder: (context, index) {
                            final order = _orders[index];
                            final orderId = order['orderId']?.toString() ?? '—';
                            final courseId = order['courseId']?.toString() ?? '—';
                            final method = order['paymentMethod']?.toString() ?? '—';
                            final evidence = order['evidenceReference']?.toString() ?? '—';
                            final busy = _savingOrderId == orderId;
                            return Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: ListTile(
                                title: Text('طلب $orderId'),
                                subtitle: Text('دورة: $courseId\nطريقة: $method\nمرجع: $evidence'),
                                isThreeLine: true,
                                trailing: busy
                                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'اعتماد',
                                            icon: const Icon(Icons.check_circle_outline, color: Colors.green),
                                            onPressed: () => _reviewOrder(order, 'approve'),
                                          ),
                                          IconButton(
                                            tooltip: 'رفض',
                                            icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                                            onPressed: () => _reviewOrder(order, 'reject'),
                                          ),
                                        ],
                                      ),
                              ),
                            );
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton(
                              onPressed: _offset > 0 && !_loading
                                  ? () => _loadOrders(requestedOffset: (_offset - _pageSize).clamp(0, 1000000))
                                  : null,
                              child: const Text('السابق'),
                            ),
                            Text('من $_offset'),
                            TextButton(
                              onPressed: _hasMore && !_loading
                                  ? () => _loadOrders(requestedOffset: _offset + _pageSize)
                                  : null,
                              child: const Text('التالي'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
