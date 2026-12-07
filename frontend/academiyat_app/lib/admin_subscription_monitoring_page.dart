import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _adminSubscriptionsStorage = FlutterSecureStorage();
const _adminSubscriptionsApiUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class AdminSubscriptionMonitoringPage extends StatefulWidget {
  const AdminSubscriptionMonitoringPage({super.key});

  @override
  State<AdminSubscriptionMonitoringPage> createState() =>
      _AdminSubscriptionMonitoringPageState();
}

class _AdminSubscriptionMonitoringPageState
    extends State<AdminSubscriptionMonitoringPage> {
  List<Map<String, dynamic>> _items = [];
  String? _status;
  String? _provider;
  String? _error;
  bool _busy = false;
  int _page = 1;
  int _pageSize = 25;
  bool _hasMore = false;

  Future<void> _load({int? page}) async {
    if (_busy) return;
    var completed = false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _adminSubscriptionsStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول بحساب المدير العام.');
      }
      final query = <String, String>{
        'page': (page ?? _page).toString(),
        'pageSize': _pageSize.toString(),
        if (_status != null) 'status': _status!,
        if (_provider != null) 'provider': _provider!,
      };
      final response = await http.get(
        Uri.parse('$_adminSubscriptionsApiUrl/api/v1/admin/billing/subscriptions')
            .replace(queryParameters: query),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 25));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}';
        throw Exception(code.toString());
      }
      if (mounted) {
        setState(() {
          _items = (decoded['items'] as List? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
          _page = page ?? _page;
          _hasMore = decoded['hasMore'] == true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _runExpirySweep() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تشغيل معالجة الاشتراكات المنتهية؟'),
        content: const Text(
          'سيتم إنهاء الاشتراكات التي انتهت فترتها، وإغلاق طلبات الشراء المعلقة الأقدم من 30 دقيقة. لا يمكن عكس انتهاء الفترة تلقائياً.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تشغيل المعالجة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _adminSubscriptionsStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول بحساب المدير العام.');
      }
      final response = await http.post(
        Uri.parse('$_adminSubscriptionsApiUrl/api/v1/admin/billing/subscriptions/expire'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'batchSize': 100}),
      ).timeout(const Duration(seconds: 30));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}';
        throw Exception(code.toString());
      }
      completed = true;
      if (mounted) {
        final expired = decoded['expiredSubscriptions'] ?? 0;
        final abandoned = decoded['expiredCheckoutIntents'] ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'انتهى التنفيذ: اشتراكات منتهية $expired، وطلبات شراء مغلقة $abandoned',
            ),
          ),
        );
        _page = 1;
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (completed) await _load(page: 1);
      }
    }
  }

  String _statusLabel(String status) => switch (status) {
    'pending' => 'قيد الانتظار',
    'trialing' => 'تجريبي',
    'active' => 'نشط',
    'past_due' => 'متأخر السداد',
    'paused' => 'متوقف مؤقتاً',
    'cancelled' => 'ملغى',
    'expired' => 'منتهي',
    'incomplete' => 'غير مكتمل',
    _ => status,
  };

  String _date(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'غير محدد';
    final local = parsed.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('متابعة اشتراكات المنصة'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _busy ? null : () => _load(page: 1),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('عرض سجلات الاشتراك مع التصفية حسب الحالة ومزود الدفع، مع أداة إدارية لمعالجة الفترات المنتهية وطلبات الشراء المهجورة.'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _runExpirySweep,
            icon: const Icon(Icons.schedule_outlined),
            label: const Text('تشغيل معالجة انتهاء الاشتراكات'),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String?>(
            value: _status,
            decoration: const InputDecoration(labelText: 'حالة الاشتراك'),
            items: const [
              DropdownMenuItem<String?>(value: null, child: Text('كل الحالات')),
              DropdownMenuItem<String?>(value: 'pending', child: Text('قيد الانتظار')),
              DropdownMenuItem<String?>(value: 'trialing', child: Text('تجريبي')),
              DropdownMenuItem<String?>(value: 'active', child: Text('نشط')),
              DropdownMenuItem<String?>(value: 'past_due', child: Text('متأخر السداد')),
              DropdownMenuItem<String?>(value: 'paused', child: Text('متوقف مؤقتاً')),
              DropdownMenuItem<String?>(value: 'cancelled', child: Text('ملغى')),
              DropdownMenuItem<String?>(value: 'expired', child: Text('منتهي')),
              DropdownMenuItem<String?>(value: 'incomplete', child: Text('غير مكتمل')),
            ],
            onChanged: _busy ? null : (value) => setState(() => _status = value),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            value: _provider,
            decoration: const InputDecoration(labelText: 'مزود الدفع'),
            items: const [
              DropdownMenuItem<String?>(value: null, child: Text('كل المزودين')),
              DropdownMenuItem<String?>(value: 'web', child: Text('الويب')),
              DropdownMenuItem<String?>(value: 'google_play', child: Text('Google Play')),
              DropdownMenuItem<String?>(value: 'apple_app_store', child: Text('Apple App Store')),
              DropdownMenuItem<String?>(value: 'local_provider', child: Text('مزود محلي')),
            ],
            onChanged: _busy ? null : (value) => setState(() => _provider = value),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _busy ? null : () => _load(page: 1),
            icon: const Icon(Icons.filter_alt_outlined),
            label: const Text('تطبيق التصفية'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 10),
          Text('السجلات في الصفحة: ${_items.length} • الصفحة $_page'),
          if (!_busy && _items.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد اشتراكات مطابقة.')),
            ),
          ..._items.map((item) => Card(
            child: ExpansionTile(
              leading: const Icon(Icons.subscriptions_outlined),
              title: Text('${item['planKey'] ?? 'خطة'} — ${_statusLabel(item['status']?.toString() ?? '')}'),
              subtitle: Text(
                '${item['amountMinor'] ?? 0} ${item['currencyCode'] ?? ''} • ${item['provider'] ?? ''}',
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: SelectableText(
                    'معرّف المستخدم: ${item['userId'] ?? '-'}\n'
                    'معرّف الاشتراك: ${item['id'] ?? '-'}\n'
                    'بداية الفترة: ${_date(item['currentPeriodStart'])}\n'
                    'نهاية الفترة: ${_date(item['currentPeriodEnd'])}\n'
                    'تاريخ الإنشاء: ${_date(item['createdAt'])}\n'
                    'الإلغاء عند نهاية الفترة: ${item['cancelAtPeriodEnd'] == true ? 'نعم' : 'لا'}',
                  ),
                ),
              ],
            ),
          )),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _busy || _page <= 1 ? null : () => _load(page: _page - 1),
                icon: const Icon(Icons.chevron_right),
                label: const Text('السابق'),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _busy || !_hasMore ? null : () => _load(page: _page + 1),
                icon: const Icon(Icons.chevron_left),
                label: const Text('التالي'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
