import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;\nimport 'admin_entitlement_usage_page.dart';

const _adminEntitlementStorage = FlutterSecureStorage();
const _adminEntitlementApiUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class AdminPlanEntitlementsPage extends StatefulWidget {
  const AdminPlanEntitlementsPage({super.key});

  @override
  State<AdminPlanEntitlementsPage> createState() =>
      _AdminPlanEntitlementsPageState();
}

class _AdminPlanEntitlementsPageState extends State<AdminPlanEntitlementsPage> {
  final _planId = TextEditingController();
  final _key = TextEditingController();
  final _quota = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _enabled = true;
  bool _busy = false;
  String? _message;
  String? _error;

  @override
  void dispose() {
    _planId.dispose();
    _key.dispose();
    _quota.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final value = await _adminEntitlementStorage.read(key: 'access_token');
    if (value == null || value.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول بحساب المدير العام.');
    }
    return value;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final token = await _token();
    final uri = Uri.parse('$_adminEntitlementApiUrl$path');
    final headers = {
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    final response = switch (method) {
      'GET' => await http.get(uri, headers: headers),
      'PUT' => await http.put(uri, headers: headers, body: jsonEncode(body)),
      _ => throw ArgumentError.value(method, 'method'),
    };
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = decoded is Map
          ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}'
          : 'HTTP ${response.statusCode}';
      throw Exception(code.toString());
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _path() =>
      '/api/v1/admin/billing/plans/${_planId.text.trim()}/entitlements';

  Future<void> _load() => _run(() async {
    final id = _planId.text.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      throw Exception('أدخل معرّف الخطة UUID صحيحاً.');
    }
    final result = await _request('GET', _path());
    if (mounted) {
      setState(() {
        _items = (result['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _message = 'تم تحميل ${_items.length} ميزة للخطة.';
      });
    }
  });

  Future<void> _save() => _run(() async {
    final id = _planId.text.trim();
    final key = _key.text.trim().toLowerCase();
    final quotaText = _quota.text.trim();
    final quota = quotaText.isEmpty ? null : int.tryParse(quotaText);
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      throw Exception('أدخل معرّف الخطة UUID صحيحاً.');
    }
    if (!RegExp(r'^[a-z][a-z0-9_.-]{1,95}$').hasMatch(key)) {
      throw Exception('مفتاح الميزة يجب أن يبدأ بحرف لاتيني ويحتوي 2 إلى 96 محرفاً.');
    }
    if (quotaText.isNotEmpty && (quota == null || quota < 0)) {
      throw Exception('الحد اختياري، ويجب أن يكون عدداً صحيحاً غير سالب.');
    }
    await _request('PUT', _path(), body: {
      'key': key,
      'enabled': _enabled,
      'quota': quota,
      'metadata': <String, dynamic>{},
    });
    _key.clear();
    _quota.clear();
    final result = await _request('GET', _path());
    if (mounted) {
      setState(() {
        _items = (result['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _message = 'تم حفظ الميزة وتحديث القائمة.';
      });
    }
  });

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('إدارة مزايا خطط الاشتراك'),
        actions: [
          IconButton(
            tooltip: 'تحميل المزايا',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'عرّف مزايا كل خطة وحدودها. استخدم مفتاحاً تقنياً ثابتاً مثل course.create أو storage.gb. ترك الحد فارغاً يعني عدم تحديد سقف رقمي لهذه الميزة.',
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AdminEntitlementUsagePage(),
              ),
            ),
            icon: const Icon(Icons.query_stats_outlined),
            label: const Text('متابعة استهلاك الحصص'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _planId,
            decoration: const InputDecoration(
              labelText: 'معرّف الخطة UUID',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.download_outlined),
            label: const Text('تحميل مزايا الخطة'),
          ),
          const Divider(height: 32),
          Text('إضافة أو تحديث ميزة', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            decoration: const InputDecoration(
              labelText: 'مفتاح الميزة',
              hintText: 'course.create',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _quota,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'الحد الرقمي (اختياري)',
              hintText: 'اتركه فارغاً بلا سقف',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _enabled,
            onChanged: _busy ? null : (value) => setState(() => _enabled = value),
            title: const Text('الميزة مفعّلة ضمن الخطة'),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ الميزة'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const Divider(height: 32),
          Text('المزايا المسجلة (${_items.length})',
              style: Theme.of(context).textTheme.titleLarge),
          if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Text('لا توجد مزايا محمّلة. أدخل معرّف الخطة ثم اضغط تحميل.'),
            ),
          for (final item in _items)
            Card(
              child: ListTile(
                leading: Icon(
                  item['enabled'] == true ? Icons.check_circle_outline : Icons.block_outlined,
                ),
                title: Text(item['key']?.toString() ?? 'ميزة'),
                subtitle: Text(
                  'الحد: ${item['quota'] ?? 'غير محدد'} • '
                  '${item['enabled'] == true ? 'مفعّلة' : 'معطّلة'}',
                ),
                trailing: IconButton(
                  tooltip: 'تعديل هذه الميزة',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _busy ? null : () {
                    setState(() {
                      _key.text = item['key']?.toString() ?? '';
                      _quota.text = item['quota']?.toString() ?? '';
                      _enabled = item['enabled'] == true;
                    });
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
