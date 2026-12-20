import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CourseReviewQueueLoader = Future<List<Map<String, dynamic>>> Function();

class CourseReviewQueuePage extends StatefulWidget {
  const CourseReviewQueuePage({super.key, this.loadQueue});

  final CourseReviewQueueLoader? loadQueue;

  @override
  State<CourseReviewQueuePage> createState() => _CourseReviewQueuePageState();
}

class _CourseReviewQueuePageState extends State<CourseReviewQueuePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _future;
  bool _busy = false;
  bool _reviewDialogOpen = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  String _localized(dynamic value, [String fallback = '']) {
    if (value is Map) {
      return (value['ar'] ?? value['en'] ?? fallback).toString();
    }
    return value?.toString() ?? fallback;
  }

  Future<List<Map<String, dynamic>>> _load() =>
      widget.loadQueue?.call() ?? _loadFromApi();

  void _reloadQueue() {
    final next = _load();
    setState(() { _future = next; });
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (!mounted) return const <Map<String, dynamic>>[];
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('هذه الصفحة متاحة للمدير العام فقط.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الدورات (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['courses'] is! List) {
      throw const FormatException('صيغة فهرس الدورات غير صحيحة.');
    }
    return (decoded['courses'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((course) {
          final review = course['reviewStatus']?.toString();
          return review == 'needs_review' || review == 'in_review';
        })
        .toList()
      ..sort((a, b) => (a['academyId']?.toString() ?? '')
          .compareTo(b['academyId']?.toString() ?? ''));
  }

  Future<void> _review(Map<String, dynamic> course, String decision) async {
    if (_busy || _reviewDialogOpen || !mounted) return;
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    if (academyId.isEmpty || courseId.isEmpty) return;
    setState(() => _reviewDialogOpen = true);
    final notes = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(decision == 'approve' ? 'اعتماد الدورة' : 'رفض الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_localized(course['title'], courseId)),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: decision == 'approve' ? 'ملاحظات (اختياري)' : 'سبب الرفض',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (decision == 'reject' && notes.text.trim().isEmpty) return;
                Navigator.pop(dialogContext, true);
              },
              child: Text(decision == 'approve' ? 'اعتماد' : 'تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) {
      notes.dispose();
      return;
    }
    setState(() => _reviewDialogOpen = false);
    if (confirmed != true || _busy) {
      notes.dispose();
      return;
    }
    if (decision == 'reject' && notes.text.trim().isEmpty) {
      notes.dispose();
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (!mounted) return;
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final detailUri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(academyId)}'
        '/courses/${Uri.encodeComponent(courseId)}',
      );
      final detailResponse = await http.get(
        detailUri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (detailResponse.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      if (detailResponse.statusCode != 200) {
        throw Exception('تعذر قراءة النسخة الحالية للدورة (HTTP ${detailResponse.statusCode}).');
      }
      if (!mounted) return;
      final detail = jsonDecode(utf8.decode(detailResponse.bodyBytes));
      if (detail is! Map) throw const FormatException('تفاصيل الدورة غير صحيحة.');
      final versionValue = detail['contentVersion'] ?? detail['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('لم يعثر النظام على رقم إصدار صالح للدورة.');
      final response = await http.post(
        Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(academyId)}'
          '/courses/${Uri.encodeComponent(courseId)}/review',
        ),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'decision': decision,
          'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول.');
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        throw Exception(code?.toString() ?? 'تعذر تنفيذ المراجعة (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = decision == 'approve' ? 'تم اعتماد الدورة.' : 'تم رفض الدورة.';
        _error = false;
        _future = _load();
      });
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      notes.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراجعة الدورات واعتماد النشر'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: (_busy || _reviewDialogOpen) ? null : _reloadQueue,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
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
                      FilledButton(onPressed: _reloadQueue, child: const Text('إعادة المحاولة')),
                    ],
                  ),
                ),
              );
            }
            final courses = snapshot.data ?? const [];
            return Column(
              children: [
                if (_message != null)
                  MaterialBanner(
                    content: Text(_message!),
                    leading: Icon(_error ? Icons.error_outline : Icons.check_circle_outline),
                    actions: [TextButton(onPressed: () => setState(() => _message = null), child: const Text('إغلاق'))],
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(Icons.rule_folder_outlined),
                      const SizedBox(width: 8),
                      Expanded(child: Text('الدورات غير المنشورة أو التي لم تحصل على اعتماد: ${courses.length}')),
                    ],
                  ),
                ),
                Expanded(
                  child: courses.isEmpty
                      ? const Center(child: Text('لا توجد دورات بانتظار المراجعة حالياً.'))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                          itemCount: courses.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final course = courses[index];
                            final id = course['id']?.toString() ?? '';
                            final academy = course['academyId']?.toString() ?? '';
                            final status = course['status']?.toString() ?? '—';
                            final review = course['reviewStatus']?.toString() ?? '—';
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(_localized(course['title'], id), style: Theme.of(context).textTheme.titleMedium),
                                    const SizedBox(height: 4),
                                    Text('الأكاديمية: $academy • الدورة: $id'),
                                    Text('حالة المحتوى: $status • المراجعة: $review'),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      alignment: WrapAlignment.start,
                                      spacing: 8,
                                      children: [
                                        FilledButton.icon(
                                          onPressed: (_busy || _reviewDialogOpen) ? null : () => _review(course, 'approve'),
                                          icon: const Icon(Icons.check),
                                          label: const Text('اعتماد'),
                                        ),
                                        OutlinedButton.icon(
                                          key: ValueKey('course-review-reject-$id'),
                                          onPressed: (_busy || _reviewDialogOpen) ? null : () => _review(course, 'reject'),
                                          icon: const Icon(Icons.close),
                                          label: const Text('رفض'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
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
