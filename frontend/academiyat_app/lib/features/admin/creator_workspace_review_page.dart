import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class CreatorWorkspaceReviewPage extends StatefulWidget {
  const CreatorWorkspaceReviewPage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<CreatorWorkspaceReviewPage> createState() => _CreatorWorkspaceReviewPageState();
}

class _CreatorWorkspaceReviewPageState extends State<CreatorWorkspaceReviewPage> {
  static const _storage = FlutterSecureStorage();
  bool _loading = true;
  String? _error;
  final Set<String> _busy = {};
  List<Map<String, dynamic>> _items = [];

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) throw Exception('انتهت جلسة المدير.');
    return token;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/creator-workspaces'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل طلبات المبدعين.');
      }
      final rows = decoded is Map ? decoded['workspaces'] as List? ?? const [] : const [];
      if (mounted) setState(() => _items = rows.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> item, String status) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final note = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(status == 'active' ? 'اعتماد مساحة المبدع' : 'إغلاق طلب المبدع'),
          content: TextField(
            controller: note,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'ملاحظة المراجعة', border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(status == 'active' ? 'اعتماد' : 'إغلاق'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true) {
      note.dispose();
      return;
    }
    setState(() => _busy.add(id));
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/creator-workspaces/$id/review'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'status': status, 'reviewNote': note.text.trim()}),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ قرار المراجعة.');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(status == 'active' ? 'تم اعتماد مساحة المبدع.' : 'تم إغلاق طلب المبدع.')),
      );
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      note.dispose();
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('مراجعة طلبات المبدعين'),
            actions: [
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                        ],
                      ),
                    ))
                  : _items.isEmpty
                      ? const Center(child: Text('لا توجد طلبات مبدعين بانتظار المراجعة.'))
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            for (final item in _items)
                              Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(item['publicSlug']?.toString() ?? 'صفحة مبدع',
                                          style: Theme.of(context).textTheme.titleLarge),
                                      const SizedBox(height: 6),
                                      SelectableText('معرّف المستخدم: ${item['userId']}'),
                                      Text('أنواع المبدع: ${(item['creatorTypes'] as List? ?? const []).join('، ')}'),
                                      Text('الحالة: ${item['status'] ?? 'pending_review'}'),
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          FilledButton.icon(
                                            onPressed: _busy.contains(item['id']?.toString()) ? null : () => _review(item, 'active'),
                                            icon: const Icon(Icons.verified_outlined),
                                            label: const Text('اعتماد'),
                                          ),
                                          OutlinedButton.icon(
                                            onPressed: _busy.contains(item['id']?.toString()) ? null : () => _review(item, 'closed'),
                                            icon: const Icon(Icons.close),
                                            label: const Text('إغلاق الطلب'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
        ),
      );
}
