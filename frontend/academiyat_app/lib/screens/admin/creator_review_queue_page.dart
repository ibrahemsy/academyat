import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CreatorReviewQueueLoader = Future<List<Map<String, dynamic>>> Function();
typedef CreatorReviewAction = Future<void> Function(
  String creatorId,
  String decision,
  String notes,
);

class CreatorReviewQueuePage extends StatefulWidget {
  const CreatorReviewQueuePage({super.key, this.loadQueue, this.reviewAction});

  final CreatorReviewQueueLoader? loadQueue;
  final CreatorReviewAction? reviewAction;

  @override
  State<CreatorReviewQueuePage> createState() => _CreatorReviewQueuePageState();
}

class _CreatorReviewQueuePageState extends State<CreatorReviewQueuePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _queue;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _queue = _load();
  }

  Future<List<Map<String, dynamic>>> _load() =>
      widget.loadQueue?.call() ?? _loadFromApi();

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/review-queue'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) {
      throw Exception('هذه الشاشة متاحة للمدير العام فقط.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل طلبات مراجعة المنشئين (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة المراجعة غير صحيحة.');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList(growable: false);
  }

  Future<void> _review(Map<String, dynamic> item, String decision) async {
    final id = item['id']?.toString();
    if (id == null || id.isEmpty || _busy) return;
    final notesController = TextEditingController();
    final notes = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(decision == 'approve' ? 'اعتماد مساحة المنشئ' : 'رفض طلب المنشئ'),
          content: TextField(
            controller: notesController,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: decision == 'approve' ? 'ملاحظات (اختياري)' : 'سبب الرفض (مطلوب)',
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final value = notesController.text.trim();
                if (decision == 'reject' && value.isEmpty) return;
                Navigator.pop(dialogContext, value);
              },
              child: Text(decision == 'approve' ? 'اعتماد' : 'تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    notesController.dispose();
    if (!mounted || notes == null) return;
    setState(() => _busy = true);
    try {
      final injectedReview = widget.reviewAction;
      if (injectedReview != null) {
        await injectedReview(id, decision, notes);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(decision == 'approve' ? 'تم اعتماد مساحة المنشئ.' : 'تم رفض الطلب.')),
        );
        setState(() { _queue = _load(); });
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (!mounted) return;
      if (token == null || token.isEmpty) throw Exception('انتهت الجلسة.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/${Uri.encodeComponent(id)}/review'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'decision': decision, 'notes': notes}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = switch (code) {
          'workspace_not_found' => 'مساحة المنشئ غير موجودة.',
          'workspace_not_awaiting_review' => 'تمت مراجعة هذا الطلب مسبقاً.',
          'creator_cannot_review_own_workspace' => 'لا يمكنك مراجعة مساحة منشئك.',
          'review_rejection_reason_required' => 'سبب الرفض مطلوب.',
          'review_notes_too_long' => 'الملاحظات أطول من الحد المسموح.',
          'invalid_review_decision' => 'قرار المراجعة غير صالح.',
          _ => 'تعذرت مراجعة الطلب (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(decision == 'approve' ? 'تم اعتماد مساحة المنشئ.' : 'تم رفض الطلب.')),
      );
      if (mounted) setState(() { _queue = _load(); });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _value(Map<String, dynamic> item, String key) =>
      item[key]?.toString().trim().isNotEmpty == true ? item[key].toString() : '—';

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراجعة منشئي المحتوى'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _busy ? null : () => setState(() { _queue = _load(); }),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _queue,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => setState(() { _queue = _load(); }),
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final items = snapshot.data ?? [];
            if (items.isEmpty) {
              return const Center(child: Text('لا توجد طلبات منشئين بانتظار المراجعة.'));
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('طلبات بانتظار المراجعة: ${items.length}',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final item in items)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_value(item, 'publicSlug'), style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          Text('البريد الإلكتروني: ${_value(item, 'email')}'),
                          Text('معرّف الحساب: ${_value(item, 'userId')}'),
                          Text('الحالة: ${_value(item, 'status')}'),
                          Text('تاريخ الإنشاء: ${_value(item, 'createdAt')}'),
                          if (_value(item, 'creatorTypes') != '—')
                            Text('مجالات المحتوى: ${_value(item, 'creatorTypes')}'),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: _busy ? null : () => _review(item, 'approve'),
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('اعتماد'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : () => _review(item, 'reject'),
                                icon: const Icon(Icons.cancel_outlined),
                                label: const Text('رفض'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_busy) const LinearProgressIndicator(),
              ],
            );
          },
        ),
      ),
    );
  }
}
