import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _usageStorage = FlutterSecureStorage();
const _usageApiUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class AdminEntitlementUsagePage extends StatefulWidget {
  const AdminEntitlementUsagePage({super.key});

  @override
  State<AdminEntitlementUsagePage> createState() =>
      _AdminEntitlementUsagePageState();
}

class _AdminEntitlementUsagePageState extends State<AdminEntitlementUsagePage> {
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  int _page = 1;
  bool _hasMore = false;

  Future<void> _load({int? page}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _usageStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول بحساب المدير العام.');
      }
      final uri = Uri.parse('$_usageApiUrl/api/v1/admin/billing/entitlement-usage')
          .replace(queryParameters: {
        'page': (page ?? _page).toString(),
        'pageSize': '25',
      });
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 25));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}';
        throw Exception(code.toString());
      }
      if (!mounted) return;
      setState(() {
        _items = (decoded['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _page = page ?? _page;
        _hasMore = decoded['hasMore'] == true;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'غير محدد';
    final date = parsed.toLocal();
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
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
        title: const Text('استهلاك مزايا الاشتراكات'),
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
          const Text(
            'متابعة استهلاك الحصص المسجلة لكل اشتراك وميزة وفترة فوترة. هذه الشاشة للقراءة فقط.',
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (!_busy && _error == null && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد سجلات استهلاك في قاعدة البيانات حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item['entitlementKey']?.toString() ?? 'ميزة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text('الخطة: ${item['planKey'] ?? '—'}'),
                    Text('المستخدم: ${item['userId'] ?? '—'}'),
                    Text('الاستهلاك: ${item['usedUnits'] ?? 0} / ${item['quota'] ?? 'غير محدود'}'),
                    const SizedBox(height: 8),
                    if (item['quota'] is num && (item['quota'] as num) > 0)
                      LinearProgressIndicator(
                        value: ((item['usedUnits'] as num? ?? 0) / (item['quota'] as num))
                            .clamp(0.0, 1.0)
                            .toDouble(),
                      )
                    else
                      const Text('لا يوجد حد رقمي لهذه الميزة'),
                    const SizedBox(height: 8),
                    Text('الفترة: ${_date(item['periodStart'])} – ${_date(item['periodEnd'])}'),
                    Text(
                      'آخر تحديث: ${_date(item['updatedAt'])}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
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
