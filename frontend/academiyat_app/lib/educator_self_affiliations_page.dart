import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _selfAffiliationStorage = FlutterSecureStorage();
const _selfAffiliationApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class EducatorSelfAffiliationsPage extends StatefulWidget {
  const EducatorSelfAffiliationsPage({super.key});

  @override
  State<EducatorSelfAffiliationsPage> createState() =>
      _EducatorSelfAffiliationsPageState();
}

class _EducatorSelfAffiliationsPageState
    extends State<EducatorSelfAffiliationsPage> {
  List<Map<String, dynamic>> _affiliations = [];
  List<Map<String, dynamic>> _academies = [];
  String? _academyId;
  String _role = 'teacher';
  bool _loading = false;
  bool _submitting = false;
  String? _error;
  String? _message;

  static const _roles = <String, String>{
    'teacher': 'مدرّس',
    'trainer': 'مدرّب',
    'lecturer': 'محاضر',
    'teaching_assistant': 'مساعد تدريس',
    'academic_reviewer': 'مراجع أكاديمي',
    'department_head': 'رئيس قسم',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async {
    final token = await _selfAffiliationStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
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
      final responses = await Future.wait([
        http.get(
          Uri.parse('$_selfAffiliationApiBaseUrl/api/v1/educator/affiliations'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20)),
        http.get(
          Uri.parse('$_selfAffiliationApiBaseUrl/api/v1/catalog/courses'),
        ).timeout(const Duration(seconds: 20)),
      ]);
      final affiliationBody = responses[0].bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(responses[0].bodyBytes));
      if (responses[0].statusCode != 200) {
        final code = affiliationBody is Map
            ? affiliationBody['code'] ?? affiliationBody['title']
            : null;
        throw Exception(code?.toString() ??
            'تعذر تحميل انتساباتك (HTTP ${responses[0].statusCode})');
      }
      if (affiliationBody is! List) {
        throw const FormatException('قائمة الانتسابات غير صحيحة.');
      }

      List<Map<String, dynamic>> academies = [];
      if (responses[1].statusCode == 200) {
        final catalogue = jsonDecode(utf8.decode(responses[1].bodyBytes));
        if (catalogue is Map) {
          academies = (catalogue['academies'] as List? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
        }
      }
      if (!mounted) return;
      setState(() {
        _affiliations = affiliationBody.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _academies = academies;
        if (_academyId == null && academies.isNotEmpty) {
          _academyId = academies.first['id']?.toString();
        }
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

  String _academyTitle(Map<String, dynamic> academy) {
    final title = academy['title'];
    if (title is Map) {
      return (title['ar'] ?? title['en'] ?? academy['id'] ?? 'أكاديمية')
          .toString();
    }
    return title?.toString() ?? academy['id']?.toString() ?? 'أكاديمية';
  }

  Future<void> _requestAffiliation() async {
    if (_submitting) return;
    if (_academyId == null || _academyId!.isEmpty) {
      setState(() => _error = 'لا توجد أكاديمية متاحة للاختيار حالياً.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$_selfAffiliationApiBaseUrl/api/v1/educator/affiliations'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'academyId': _academyId, 'role': _role}),
      ).timeout(const Duration(seconds: 20));
      final body = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        final code = body is Map ? body['code'] ?? body['title'] : null;
        final messages = <String, String>{
          'educator_profile_required': 'أكمل ملف المدرّس أولاً ثم أرسل طلب الانتساب.',
          'academy_not_found': 'الأكاديمية غير موجودة أو غير مفعّلة.',
          'affiliation_already_exists': 'يوجد طلب أو انتساب سابق بالدور نفسه لهذه الأكاديمية.',
          'invalid_affiliation_role': 'الدور المحدد غير صالح.',
          'database_unavailable': 'الخدمة غير متاحة مؤقتاً. حاول لاحقاً.',
        };
        throw Exception(messages[code?.toString()] ??
            'تعذر إرسال الطلب (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() => _message =
          'تم إرسال طلب الانتساب بنجاح. سيظهر بحالة قيد المراجعة حتى يصدر القرار.');
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _withdraw(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _submitting) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('سحب طلب الانتساب'),
          content: const Text('هل تريد سحب طلب الانتساب المعلّق؟ لن يعود الطلب قابلاً للمراجعة بعد السحب.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إبقاء الطلب'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('سحب الطلب'),
            ),
          ],
        ),
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() {
      _submitting = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.delete(
        Uri.parse('$_selfAffiliationApiBaseUrl/api/v1/educator/affiliations/$id'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 204) {
        final body = response.bodyBytes.isEmpty
            ? null
            : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر سحب طلب الانتساب.');
      }
      if (!mounted) return;
      setState(() => _message = 'تم سحب طلب الانتساب.');
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _statusLabel(String? status) => switch (status) {
        'pending' => 'قيد المراجعة',
        'active' => 'انتساب فعّال',
        'suspended' => 'موقوف',
        'ended' => 'منتهٍ',
        'rejected' => 'مرفوض',
        'withdrawn' => 'تم سحبه',
        _ => status ?? 'غير محدد',
      };

  Color _statusColor(String? status, ColorScheme colors) => switch (status) {
        'active' => colors.primary,
        'pending' => colors.tertiary,
        'rejected' || 'suspended' => colors.error,
        _ => colors.onSurfaceVariant,
      };

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('انتساباتي إلى الأكاديميات'),
            actions: [
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('طلبات وانتسابات الأكاديميات',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text(
                'أرسل طلباً للانضمام إلى أكاديمية بدور تدريسي مناسب، وتابع حالة الطلب من هذه الصفحة.',
              ),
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
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('طلب انتساب جديد',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _academyId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الأكاديمية',
                          border: OutlineInputBorder(),
                        ),
                        items: _academies.map((academy) {
                          final id = academy['id']?.toString() ?? '';
                          return DropdownMenuItem<String>(
                            value: id,
                            child: Text(_academyTitle(academy),
                                overflow: TextOverflow.ellipsis),
                          );
                        }).toList(),
                        onChanged: _submitting
                            ? null
                            : (value) => setState(() => _academyId = value),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: _role,
                        decoration: const InputDecoration(
                          labelText: 'الدور المطلوب',
                          border: OutlineInputBorder(),
                        ),
                        items: _roles.entries.map((entry) =>
                            DropdownMenuItem<String>(
                              value: entry.key,
                              child: Text(entry.value),
                            )).toList(),
                        onChanged: _submitting
                            ? null
                            : (value) {
                                if (value != null) setState(() => _role = value);
                              },
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _submitting || _loading
                            ? null
                            : _requestAffiliation,
                        icon: _submitting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_outlined),
                        label: const Text('إرسال طلب الانتساب'),
                      ),
                      if (_academies.isEmpty && !_loading)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text('تعذر عرض الأكاديميات. حدّث الصفحة أو تحقق من كتالوج المنصة.'),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('سجل انتساباتي (${_affiliations.length})',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              if (!_loading && _affiliations.isEmpty && _error == null)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('لا توجد طلبات أو انتسابات مسجلة حتى الآن.'),
                  ),
                ),
              for (final item in _affiliations)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_outlined),
                    title: Text('الأكاديمية: ${item['academyId'] ?? '—'}'),
                    subtitle: Text(
                      'الدور: ${_roles[item['role']] ?? item['role'] ?? '—'}\n'
                      'تاريخ الطلب: ${item['createdAt'] ?? '—'}',
                    ),
                    isThreeLine: true,
                    trailing: item['status'] == 'pending'
                        ? TextButton(
                            onPressed: _submitting ? null : () => _withdraw(item),
                            child: const Text('سحب الطلب'),
                          )
                        : Text(
                            _statusLabel(item['status']?.toString()),
                            style: TextStyle(
                              color: _statusColor(
                                  item['status']?.toString(),
                                  Theme.of(context).colorScheme),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
            ],
          ),
        ),
      );
}
