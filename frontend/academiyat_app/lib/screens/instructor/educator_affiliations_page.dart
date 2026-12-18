import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class EducatorAffiliationsPage extends StatefulWidget {
  const EducatorAffiliationsPage({
    super.key,
    this.httpClient,
    this.loadAccessToken,
    this.clearAccessToken,
  });

  final http.Client? httpClient;
  final Future<String?> Function()? loadAccessToken;
  final Future<void> Function()? clearAccessToken;

  @override
  State<EducatorAffiliationsPage> createState() => _EducatorAffiliationsPageState();
}

class _EducatorAffiliationsPageState extends State<EducatorAffiliationsPage> {
  final _auth = AuthService();
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  String? _academyId;
  String _role = 'teacher';
  List<Map<String, dynamic>> _academies = [];
  List<Map<String, dynamic>> _affiliations = [];
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async {
    final token = await (widget.loadAccessToken?.call() ??
        _auth.ensureAccessToken());
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  Future<http.Response> _get(Uri uri, Map<String, String> headers) =>
      widget.httpClient == null
          ? http.get(uri, headers: headers)
          : widget.httpClient!.get(uri, headers: headers);

  Future<http.Response> _post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) =>
      widget.httpClient == null
          ? http.post(uri, headers: headers, body: body)
          : widget.httpClient!.post(uri, headers: headers, body: body);

  Future<void> _clearAccessToken() =>
      widget.clearAccessToken?.call() ?? _auth.clearToken();

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    setState(() { _loading = true; _error = null; });
    try {
      final token = await _token();
      final headers = {'Authorization': 'Bearer $token'};
      final responses = await Future.wait([
        _get(Uri.parse('$apiBaseUrl/api/v1/catalog/academies'), headers)
            .timeout(const Duration(seconds: 15)),
        _get(Uri.parse('$apiBaseUrl/api/v1/educator/affiliations'), headers)
            .timeout(const Duration(seconds: 15)),
      ]);
      if (!mounted || generation != _loadGeneration) return;
      if (responses.any((r) => r.statusCode == 401)) {
        await _clearAccessToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (responses[0].statusCode != 200) {
        throw Exception('تعذر تحميل قائمة الأكاديميات (HTTP ${responses[0].statusCode}).');
      }
      if (responses[1].statusCode != 200) {
        throw Exception('تعذر تحميل طلبات الانتساب (HTTP ${responses[1].statusCode}).');
      }
      final academyJson = jsonDecode(utf8.decode(responses[0].bodyBytes));
      final affiliationJson = jsonDecode(utf8.decode(responses[1].bodyBytes));
      if (academyJson is! List || affiliationJson is! List) {
        throw const FormatException('استجابة الخادم غير صحيحة.');
      }
      final academies = academyJson.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList();
      final affiliations = affiliationJson.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList();
      if (!mounted) return;
      setState(() {
        _academies = academies;
        _affiliations = affiliations;
        if (_academyId == null || !academies.any((a) => a['id']?.toString() == _academyId)) {
          _academyId = academies.isEmpty ? null : academies.first['id']?.toString();
        }
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  Map<String, dynamic>? _academyById(String id) {
    for (final academy in _academies) {
      if (academy['id']?.toString() == id) return academy;
    }
    return null;
  }

  String _academyName(Map<String, dynamic> academy) {
    final names = academy['displayName'];
    if (names is Map) {
      final ar = names['ar']?.toString().trim() ?? '';
      final en = names['en']?.toString().trim() ?? '';
      if (ar.isNotEmpty) return ar;
      if (en.isNotEmpty) return en;
    }
    return academy['id']?.toString() ?? 'أكاديمية';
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

  String _statusLabel(String? status) => switch (status) {
    'pending' => 'بانتظار موافقة الأكاديمية',
    'active' => 'انتساب نشط',
    'rejected' => 'مرفوض',
    'suspended' => 'موقوف',
    _ => status ?? '—',
  };

  Future<void> _request() async {
    final academyId = _academyId;
    if (!mounted || _submitting || academyId == null || academyId.isEmpty) {
      return;
    }
    setState(() => _submitting = true);
    try {
      final token = await _token();
      if (!mounted) return;
      final response = await _post(
        Uri.parse('$apiBaseUrl/api/v1/educator/affiliations'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'academyId': academyId, 'role': _role}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _clearAccessToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode == 201) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال طلب الانتساب إلى الأكاديمية.')),
        );
        await _load();
        return;
      }
      var code = '';
      try { code = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)['code']?.toString() ?? ''; } catch (_) {}
      final message = switch (code) {
        'educator_profile_required' => 'أكمل الملف التعريفي للمدرّس أولاً.',
        'affiliation_already_exists' => 'يوجد طلب انتساب أو انتساب سابق لهذه الأكاديمية.',
        'academy_not_found' => 'الأكاديمية غير موجودة أو غير نشطة.',
        'invalid_affiliation_role' => 'نوع الانتساب غير صالح.',
        _ => 'تعذر إرسال الطلب (HTTP ${response.statusCode}).',
      };
      throw Exception(message);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('انتساب المدرّس إلى الأكاديميات'),
          actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث')],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                    ]),
                  ))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('طلب انتساب جديد', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 8),
                          const Text('اختر الأكاديمية والدور المطلوب. لن تتمكن من إدارة دوراتها إلا بعد موافقة الأكاديمية وتفعيل الانتساب.'),
                          const SizedBox(height: 16),
                          if (_academies.isEmpty)
                            const Text('لا توجد أكاديميات نشطة متاحة حالياً.')
                          else
                            DropdownButtonFormField<String>(
                              value: _academyId,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'الأكاديمية', border: OutlineInputBorder()),
                              items: _academies.map((a) => DropdownMenuItem<String>(
                                value: a['id']?.toString(),
                                child: Text(_academyName(a), overflow: TextOverflow.ellipsis),
                              )).toList(),
                              onChanged: _submitting ? null : (v) => setState(() => _academyId = v),
                            ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            value: _role,
                            decoration: const InputDecoration(labelText: 'نوع الانتساب', border: OutlineInputBorder()),
                            items: const [
                              DropdownMenuItem(value: 'teacher', child: Text('مدرّس')),
                              DropdownMenuItem(value: 'trainer', child: Text('مدرّب')),
                              DropdownMenuItem(value: 'lecturer', child: Text('محاضر')),
                              DropdownMenuItem(value: 'teaching_assistant', child: Text('مساعد تدريس')),
                              DropdownMenuItem(value: 'academic_reviewer', child: Text('مراجع أكاديمي')),
                              DropdownMenuItem(value: 'department_head', child: Text('رئيس قسم')),
                            ],
                            onChanged: _submitting ? null : (v) => setState(() => _role = v ?? 'teacher'),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            onPressed: _submitting || _academyId == null ? null : _request,
                            icon: _submitting
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.send),
                            label: Text(_submitting ? 'جارٍ إرسال الطلب...' : 'إرسال طلب الانتساب'),
                          ),
                        ]),
                      )),
                      const SizedBox(height: 16),
                      Text('طلبات وانتسابات الأكاديميات', style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      if (_affiliations.isEmpty)
                        const Card(child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لا توجد طلبات انتساب مسجلة حتى الآن.'),
                        ))
                      else
                        ..._affiliations.map((a) {
                          final id = a['academyId']?.toString() ?? '';
                          final academy = _academyById(id);
                          return Card(child: ListTile(
                            leading: const Icon(Icons.account_balance_outlined),
                            title: Text(academy == null ? id : _academyName(academy)),
                            subtitle: Text('${_roleLabel(a['role']?.toString())} • ${_statusLabel(a['status']?.toString())}'),
                          ));
                        }),
                    ],
                  ),
      ),
    );
  }
}
