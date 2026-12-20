import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef EducatorAffiliationQueueLoader =
    Future<List<Map<String, dynamic>>> Function();
typedef EducatorAffiliationReviewer =
    Future<void> Function(String affiliationId, String decision);

class EducatorAffiliationReviewPage extends StatefulWidget {
  const EducatorAffiliationReviewPage({
    this.loadQueue,
    this.reviewAffiliation,
    super.key,
  });

  final EducatorAffiliationQueueLoader? loadQueue;
  final EducatorAffiliationReviewer? reviewAffiliation;

  @override
  State<EducatorAffiliationReviewPage> createState() =>
      _EducatorAffiliationReviewPageState();
}

class _EducatorAffiliationReviewPageState
    extends State<EducatorAffiliationReviewPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _queue;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _queue = _load();
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول بحساب الإدارة العامة.');
    return token;
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.loadQueue != null) return widget.loadQueue!();
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/educators/affiliations/review-queue'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('هذه الصفحة متاحة للمسؤول العام فقط.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل طلبات الانتساب (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الانتساب غير صحيحة.');
    return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _review(Map<String, dynamic> item, String decision) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _busyIds.contains(id)) return;
    setState(() => _busyIds.add(id));
    try {
      if (widget.reviewAffiliation != null) {
        await widget.reviewAffiliation!(id, decision);
      } else {
        final token = await _token();
        if (!mounted) return;
        final response = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/admin/educators/affiliations/${Uri.encodeComponent(id)}/review'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode({'decision': decision}),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode == 403) {
          throw Exception('لا تملك صلاحية مراجعة طلبات الانتساب.');
        }
        if (response.statusCode != 200) {
          var code = 'HTTP ${response.statusCode}';
          try {
            final body = jsonDecode(utf8.decode(response.bodyBytes));
            if (body is Map && body['code'] != null) code = body['code'].toString();
          } catch (_) {}
          throw Exception('تعذر تنفيذ القرار: $code');
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(decision == 'approve' ? 'تم اعتماد الانتساب.' : 'تم رفض طلب الانتساب.'),
      ));
      setState(() { _queue = _load(); });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(id));
    }
  }

  String _roleLabel(String? role) => switch (role) {
    'teacher' => 'مدرّس',
    'trainer' => 'مدرّب',
    'lecturer' => 'محاضر',
    'teaching_assistant' => 'مساعد تدريس',
    'academic_reviewer' => 'مراجع أكاديمي',
    'department_head' => 'رئيس قسم',
    _ => role ?? '—',
  };

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات انتساب المدرّسين'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => setState(() { _queue = _load(); }),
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
            return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => setState(() { _queue = _load(); }),
                  child: const Text('إعادة المحاولة')),
              ]),
            ));
          }
          final items = snapshot.data ?? [];
          if (items.isEmpty) return const Center(child: Text('لا توجد طلبات انتساب معلّقة.'));
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              final id = item['id']?.toString() ?? '';
              final busy = _busyIds.contains(id);
              return Card(child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('الأكاديمية: ${item['academyId'] ?? '—'}',
                    style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text('معرّف المدرّس: ${item['userId'] ?? '—'}'),
                  Text('الدور المطلوب: ${_roleLabel(item['role']?.toString())}'),
                  Text('تاريخ الطلب: ${item['createdAt'] ?? '—'}'),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: busy ? null : () => _review(item, 'approve'),
                      icon: const Icon(Icons.check),
                      label: const Text('اعتماد الانتساب'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => _review(item, 'reject'),
                      icon: const Icon(Icons.close),
                      label: const Text('رفض الطلب'),
                    ),
                    if (busy) const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  ]),
                ]),
              ));
            },
          );
        },
      ),
    ),
  );
}
