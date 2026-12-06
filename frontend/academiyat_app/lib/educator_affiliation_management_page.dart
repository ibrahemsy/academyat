import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _managementStorage = FlutterSecureStorage();
const _managementApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class EducatorAffiliationManagementPage extends StatefulWidget {
  const EducatorAffiliationManagementPage({super.key});

  @override
  State<EducatorAffiliationManagementPage> createState() =>
      _EducatorAffiliationManagementPageState();
}

class _EducatorAffiliationManagementPageState
    extends State<EducatorAffiliationManagementPage> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  String? _error;
  String? _message;
  String? _busyId;

  Future<String> _token() async {
    final token = await _managementStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    }
    return token;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$_managementApiBaseUrl/api/v1/admin/educator-affiliations/managed'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final body = response.bodyBytes.isEmpty
          ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل الانتسابات (HTTP ${response.statusCode}).');
      }
      if (body is! List) throw const FormatException('صيغة بيانات الانتسابات غير صحيحة.');
      if (!mounted) return;
      setState(() => _items = body.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(Map<String, dynamic> item, String status) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _busyId != null) return;
    final isEnd = status == 'ended';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(isEnd ? 'إنهاء الانتساب' : status == 'suspended' ? 'إيقاف الانتساب' : 'إعادة تفعيل الانتساب'),
          content: Text(isEnd
              ? 'سيصبح هذا الانتساب منتهياً ولن يمكن إعادة تفعيله.'
              : status == 'suspended'
                  ? 'سيتم إيقاف صلاحية هذا الانتساب.'
                  : 'سيتم إعادة تفعيل الانتساب الموقوف.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأكيد')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() { _busyId = id; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.patch(
        Uri.parse('$_managementApiBaseUrl/api/v1/admin/educator-affiliations/$id/status'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'status': status}),
      ).timeout(const Duration(seconds: 20));
      final body = response.bodyBytes.isEmpty
          ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تغيير حالة الانتساب (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() => _message = isEnd ? 'تم إنهاء الانتساب.' :
          status == 'suspended' ? 'تم إيقاف الانتساب.' : 'تمت إعادة تفعيل الانتساب.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _card(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? '';
    final id = item['id']?.toString() ?? '';
    final busy = _busyId == id;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(item['educatorDisplayName']?.toString() ?? 'مدرّس بدون اسم',
              style: Theme.of(context).textTheme.titleMedium),
          Text('الأكاديمية: ${item['academyName'] ?? item['academyId'] ?? '—'}'),
          SelectableText('معرّف المدرّس: ${item['userId'] ?? '—'}'),
          Text('الدور: ${item['role'] ?? '—'}'),
          Text('الحالة: ${status == 'active' ? 'فعّال' : 'موقوف'}'),
          Text('تاريخ الاعتماد: ${item['approvedAt'] ?? '—'}'),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            if (status == 'active') ...[
              OutlinedButton.icon(
                onPressed: _busyId != null ? null : () => _change(item, 'suspended'),
                icon: const Icon(Icons.pause_circle_outline), label: const Text('إيقاف'),
              ),
              FilledButton.icon(
                onPressed: _busyId != null ? null : () => _change(item, 'ended'),
                icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.block_outlined),
                label: const Text('إنهاء'),
              ),
            ] else
              FilledButton.icon(
                onPressed: _busyId != null ? null : () => _change(item, 'active'),
                icon: const Icon(Icons.play_circle_outline), label: const Text('إعادة تفعيل'),
              ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('إدارة انتسابات المدرّسين'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text('الانتسابات الفعّالة والموقوفة', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        const Text('يمكن للمدير إيقاف انتساب أو إنهاؤه، أو إعادة تفعيل انتساب موقوف. كل تغيير يسجّل في سجل التدقيق.'),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
        if (_message != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
        Text('الانتسابات: ${_items.length}'),
        if (!_loading && _items.isEmpty && _error == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد انتسابات فعّالة أو موقوفة.'))),
        for (final item in _items) _card(item),
      ]),
    ),
  );
}
