import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _reviewTokenStorage = FlutterSecureStorage();
const _educatorReviewApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class EducatorProfileReviewPage extends StatefulWidget {
  const EducatorProfileReviewPage({super.key});

  @override
  State<EducatorProfileReviewPage> createState() => _EducatorProfileReviewPageState();
}

class _EducatorProfileReviewPageState extends State<EducatorProfileReviewPage> {
  List<Map<String, dynamic>> _profiles = [];
  bool _loading = false;
  String? _error;
  String? _message;
  String? _processingUserId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async {
    final token = await _reviewTokenStorage.read(key: 'access_token');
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
        Uri.parse('$_educatorReviewApiBaseUrl/api/v1/admin/educator-profiles/submissions'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل طلبات المدرّسين (HTTP ${response.statusCode})');
      }
      if (decoded is! List) {
        throw const FormatException('استجابة قائمة المدرّسين غير صحيحة.');
      }
      if (!mounted) return;
      setState(() {
        _profiles = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> profile, String status) async {
    final userId = profile['userId']?.toString() ?? '';
    if (userId.isEmpty || _processingUserId != null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(status == 'published' ? 'اعتماد ملف المدرّس' : 'تعليق ملف المدرّس'),
          content: Text(
            status == 'published'
                ? 'سيصبح ملف ${profile['displayName'] ?? 'المدرّس'} معتمداً. هل تريد المتابعة؟'
                : 'سيتم تعليق ملف ${profile['displayName'] ?? 'المدرّس'} ومنع اعتماده حالياً. هل تريد المتابعة؟',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(status == 'published' ? 'اعتماد' : 'تعليق'),
            ),
          ],
        ),
      ),
    );
    if (approved != true || !mounted) return;

    setState(() {
      _processingUserId = userId;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$_educatorReviewApiBaseUrl/api/v1/admin/educator-profiles/$userId/review'),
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
        throw Exception(code?.toString() ?? 'تعذرت مراجعة ملف المدرّس (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _profiles.removeWhere((item) => item['userId']?.toString() == userId);
        _message = status == 'published' ? 'تم اعتماد ملف المدرّس.' : 'تم تعليق ملف المدرّس.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _processingUserId = null);
    }
  }

  Widget _profileCard(Map<String, dynamic> profile) {
    final userId = profile['userId']?.toString() ?? '';
    final languages = (profile['languages'] as List? ?? const []).join('، ');
    final modes = (profile['teachingModes'] as List? ?? const []).join('، ');
    final categories = (profile['categories'] as List? ?? const []).join('، ');
    final isProcessing = _processingUserId == userId;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(child: Icon(Icons.person_outline)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile['displayName']?.toString() ?? 'مدرّس دون اسم',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(profile['countryCode']?.toString() ?? 'بلد غير محدد'),
                    ],
                  ),
                ),
                Chip(label: Text(profile['status']?.toString() ?? 'submitted')),
              ],
            ),
            if ((profile['biography']?.toString() ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(profile['biography'].toString()),
            ],
            const SizedBox(height: 8),
            Text('اللغات: ${languages.isEmpty ? 'غير محدد' : languages}'),
            Text('أنماط التدريس: ${modes.isEmpty ? 'غير محدد' : modes}'),
            Text('التخصصات: ${categories.isEmpty ? 'غير محدد' : categories}'),
            if (profile['experienceYears'] != null)
              Text('الخبرة: ${profile['experienceYears']} سنة'),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: isProcessing || _processingUserId != null
                      ? null
                      : () => _review(profile, 'suspended'),
                  icon: const Icon(Icons.pause_circle_outline),
                  label: const Text('تعليق'),
                ),
                FilledButton.icon(
                  onPressed: isProcessing || _processingUserId != null
                      ? null
                      : () => _review(profile, 'published'),
                  icon: isProcessing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.verified_outlined),
                  label: const Text('اعتماد المدرّس'),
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
            title: const Text('مراجعة ملفات المدرّسين'),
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
              Text(
                'طلبات اعتماد المدرّسين المستقلين',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              const Text('راجع بيانات المدرّس وتخصصاته قبل إتاحة ملفه للطلاب في المنصة.'),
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
              Text('طلبات قيد المراجعة: ${_profiles.length}'),
              if (!_loading && _profiles.isEmpty && _error == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: Text('لا توجد طلبات اعتماد حالياً.')),
                ),
              for (final profile in _profiles) _profileCard(profile),
            ],
          ),
        ),
      );
}
