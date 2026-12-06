import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _affiliationTokenStorage = FlutterSecureStorage();
const _affiliationApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class EducatorAffiliationReviewPage extends StatefulWidget {
  const EducatorAffiliationReviewPage({super.key});

  @override
  State<EducatorAffiliationReviewPage> createState() =>
      _EducatorAffiliationReviewPageState();
}

class _EducatorAffiliationReviewPageState
    extends State<EducatorAffiliationReviewPage> {
  List<Map<String, dynamic>> _requests = [];
  bool _loading = false;
  String? _error;
  String? _message;
  String? _processingId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async {
    final token = await _affiliationTokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    }
    return token;
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$_affiliationApiBaseUrl/api/v1/admin/educator-affiliations/submissions'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ??
            'تعذر تحميل طلبات الانتساب (HTTP ${response.statusCode})');
      }
      if (decoded is! List) {
        throw const FormatException('استجابة طلبات الانتساب غير صحيحة.');
      }
      if (!mounted) return;
      setState(() {
        _requests = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> request, String status) async {
    final id = request['id']?.toString() ?? '';
    if (id.isEmpty || _processingId != null) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(status == 'active' ? 'الموافقة على الانتساب' : 'رفض طلب الانتساب'),
          content: Text(status == 'active'
              ? 'سيصبح انتساب المدرّس إلى هذه الأكاديمية فعالاً. هل تريد المتابعة؟'
              : 'سيتم رفض طلب الانتساب. هل تريد المتابعة؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(status == 'active' ? 'موافقة' : 'رفض'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;

    setState(() {
      _processingId = id;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$_affiliationApiBaseUrl/api/v1/admin/educator-affiliations/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'status': status}),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ??
            'تعذرت مراجعة طلب الانتساب (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _requests.removeWhere((item) => item['id']?.toString() == id);
        _message = status == 'active'
            ? 'تمت الموافقة على طلب الانتساب.'
            : 'تم رفض طلب الانتساب.';
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _processingId = null);
    }
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final id = request['id']?.toString() ?? '';
    final busy = _processingId == id;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(request['educatorDisplayName']?.toString().isNotEmpty == true
                ? request['educatorDisplayName'].toString()
                : 'مدرّس بدون اسم',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('الأكاديمية: ${request['academyName'] ?? request['academyId'] ?? '—'}'),
            SelectableText('معرّف المدرّس: ${request['userId'] ?? '—'}'),
            Text('الدور المطلوب: ${request['role'] ?? '—'}'),
            Text('تاريخ الطلب: ${request['createdAt'] ?? '—'}'),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _processingId != null
                      ? null
                      : () => _review(request, 'rejected'),
                  icon: const Icon(Icons.close),
                  label: const Text('رفض'),
                ),
                FilledButton.icon(
                  onPressed: _processingId != null
                      ? null
                      : () => _review(request, 'active'),
                  icon: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('الموافقة'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('مراجعة طلبات انتساب المدرّسين'),
            actions: [
              IconButton(
                tooltip: 'تحديث الطلبات',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('طلبات انتساب المدرّسين إلى الأكاديميات',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text('راجع الأكاديمية والدور المطلوب قبل اعتماد الانتساب.'),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!),
                  ),
                ),
              if (_message != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_message!),
                  ),
                ),
              const SizedBox(height: 12),
              Text('طلبات قيد المراجعة: ${_requests.length}'),
              if (!_loading && _requests.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: Text('لا توجد طلبات انتساب حالياً.')),
                ),
              for (final request in _requests) _requestCard(request),
            ],
          ),
        ),
      );
}
