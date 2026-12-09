import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class CommissionRulesPage extends StatefulWidget {
  const CommissionRulesPage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<CommissionRulesPage> createState() => _CommissionRulesPageState();
}

class _CommissionRulesPageState extends State<CommissionRulesPage> {
  final _storage = const FlutterSecureStorage();
  final _creatorId = TextEditingController();
  final _percentage = TextEditingController(text: '20');
  String _productType = 'course';
  bool _busy = false;
  String? _message;
  List<Map<String, dynamic>> _rules = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _creatorId.dispose();
    _percentage.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    return {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
  }

  Future<void> _load() async {
    setState(() { _busy = true; _message = null; });
    try {
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/commission-rules'),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل القواعد (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final items = (decoded['rules'] as List<dynamic>? ?? const []);
      if (!mounted) return;
      setState(() => _rules = items.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final percentage = double.tryParse(_percentage.text.trim());
    final creatorText = _creatorId.text.trim();
    if (percentage == null || percentage < 0 || percentage > 100) {
      setState(() => _message = 'أدخل نسبة بين 0 و100.');
      return;
    }
    if (creatorText.isNotEmpty &&
        !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(creatorText)) {
      setState(() => _message = 'معرّف المبدع يجب أن يكون UUID صحيحاً.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/commission-rules'),
        headers: await _headers(),
        body: jsonEncode({
          'creatorProfileId': creatorText.isEmpty ? null : creatorText,
          'productType': _productType,
          'commissionBasisPoints': (percentage * 100).round(),
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 201) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(body is Map ? (body['code'] ?? 'تعذر إنشاء القاعدة') : 'تعذر إنشاء القاعدة');
      }
      _creatorId.clear();
      await _load();
      if (mounted) setState(() => _message = 'تم إنشاء القاعدة الجديدة.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deactivate(String id) async {
    setState(() { _busy = true; _message = null; });
    try {
      final response = await http.delete(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/commission-rules/$id'),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('تعذر إيقاف القاعدة (HTTP ${response.statusCode})');
      await _load();
      if (mounted) setState(() => _message = 'تم إيقاف القاعدة.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    return parsed == null ? '—' : parsed.toLocal().toString().split('.').first;
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('قواعد عمولة المنصة'),
        actions: [IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('إنشاء قاعدة عمولة', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _productType,
                    decoration: const InputDecoration(labelText: 'نوع المنتج'),
                    items: const [
                      DropdownMenuItem(value: 'course', child: Text('الدورات')),
                      DropdownMenuItem(value: 'subscription', child: Text('الاشتراكات')),
                      DropdownMenuItem(value: 'live_session', child: Text('الجلسات المباشرة')),
                      DropdownMenuItem(value: 'digital_resource', child: Text('الموارد الرقمية')),
                    ],
                    onChanged: _busy ? null : (value) => setState(() => _productType = value ?? 'course'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _creatorId,
                    decoration: const InputDecoration(
                      labelText: 'معرّف المبدع (اختياري)',
                      helperText: 'اتركه فارغاً لتكون القاعدة عامة لكل المبدعين.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _percentage,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'حصة المنصة (%)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _create,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة قاعدة'),
                  ),
                  const Text(
                    'القواعد الحالية في هذه النسخة عامة أو خاصة بمبدع، دون تخصيص حسب الدولة. تُحفظ كإصدارات ولا يُحذف سجلها التاريخي.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          if (_message != null) Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(_message!, style: TextStyle(
              color: _message!.contains('تم ') ? Colors.green : Theme.of(context).colorScheme.error,
            )),
          ),
          Text('القواعد المسجلة', style: Theme.of(context).textTheme.titleLarge),
          if (_busy && _rules.isEmpty) const Center(child: CircularProgressIndicator()),
          if (!_busy && _rules.isEmpty) const Padding(
            padding: EdgeInsets.all(20),
            child: Text('لا توجد قواعد عمولة بعد. أضف قاعدة عامة قبل اعتماد أول دفعة لمبدع.'),
          ),
          for (final rule in _rules)
            Card(
              child: ListTile(
                title: Text('${rule['productType']} • ${(rule['commissionBasisPoints'] as num? ?? 0) / 100}% للمنصة'),
                subtitle: Text(
                  '${rule['creatorProfileId'] ?? 'قاعدة عامة'}\n'
                  'من: ${_date(rule['effectiveFrom'])} • إلى: ${_date(rule['effectiveUntil'])}',
                ),
                isThreeLine: true,
                trailing: rule['effectiveUntil'] == null
                    ? IconButton(
                        tooltip: 'إيقاف القاعدة',
                        onPressed: _busy ? null : () => _deactivate(rule['id'].toString()),
                        icon: const Icon(Icons.pause_circle_outline),
                      )
                    : const Chip(label: Text('منتهية')),
              ),
            ),
        ],
      ),
    ),
  );
}
