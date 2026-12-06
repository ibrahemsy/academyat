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
  final TextEditingController _searchController = TextEditingController();
  String _statusFilter = 'all';
  int _page = 1;
  int _totalCount = 0;
  static const int _pageSize = 25;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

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

  Future<void> _load({int? requestedPage}) async {
    if (_loading) return;
    final targetPage = requestedPage ?? _page;
    setState(() { _loading = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$_managementApiBaseUrl/api/v1/admin/educator-affiliations/managed').replace(queryParameters: {
          'search': _searchController.text.trim(),
          'status': _statusFilter,
          'page': '$targetPage',
          'pageSize': '$_pageSize',
        }),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final body = response.bodyBytes.isEmpty
          ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل الانتسابات (HTTP ${response.statusCode}).');
      }
      if (body is! Map || body['items'] is! List) {
        throw const FormatException('صيغة بيانات الانتسابات غير صحيحة.');
      }
      if (!mounted) return;
      setState(() {
        _items = (body['items'] as List).whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _totalCount = (body['totalCount'] as num?)?.toInt() ?? 0;
        _page = (body['page'] as num?)?.toInt() ?? targetPage;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _provision(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تفعيل عضوية المدرّس في الأكاديمية'),
          content: const Text('سيتم إنشاء عضوية مدرّس فعّالة لتمكين الإسناد إلى الدورات. لن يتم تغيير أي عضوية موجودة بدور آخر أو بحالة غير فعّالة.'),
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
      final response = await http.post(
        Uri.parse('$_managementApiBaseUrl/api/v1/admin/educator-affiliations/$id/provision'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final body = response.bodyBytes.isEmpty
          ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final code = body is Map ? body['code'] ?? body['title'] : null;
        final messages = <String, String>{
          'affiliation_not_active': 'يجب أن يكون الانتساب معتمداً وفعّالاً أولاً.',
          'affiliation_not_current': 'لم تبدأ فترة الانتساب بعد أو أن تاريخ انتهائه قد مضى.',
          'academy_not_active': 'الأكاديمية غير فعّالة حالياً.',
          'educator_account_inactive': 'حساب المدرّس غير فعّال.',
          'affiliation_role_not_eligible': 'هذا الدور لا يمنح صلاحية التدريس وإسناد الدورات.',
          'membership_role_conflict': 'للمستخدم عضوية بدور آخر؛ لم يتم تغييرها.',
          'membership_not_active': 'توجد عضوية مدرّس غير فعّالة؛ لم تتم إعادة تفعيلها تلقائياً.',
        };
        throw Exception(messages[code?.toString()] ?? code?.toString() ?? 'تعذر تفعيل عضوية المدرّس.');
      }
      if (!mounted) return;
      setState(() => _message = 'تم ربط الانتساب بعضوية مدرّس فعّالة في الأكاديمية.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busyId = null);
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
    final membershipRole = item['membershipRole']?.toString();
    final membershipStatus = item['membershipStatus']?.toString();
    final withinValidityPeriod = item['withinValidityPeriod'] == true;
    final hasCourseAccess = status == 'active' && withinValidityPeriod && membershipRole == 'instructor' && membershipStatus == 'active';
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
          Text('عضوية الأكاديمية: ${membershipRole == null ? 'غير منشأة' : '$membershipRole • $membershipStatus'}'),
          Text('صلاحية الدورات: ${hasCourseAccess ? 'متاحة ضمن فترة الانتساب' : 'غير متاحة حالياً'}'),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            if (status == 'active' &&
                item['membershipRole'] == null &&
                const ['teacher', 'trainer', 'lecturer', 'teaching_assistant'].contains(item['role']))
              FilledButton.icon(
                onPressed: _busyId != null ? null : () => _provision(item),
                icon: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('إنشاء عضوية المدرّس'),
              ),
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
        const Text('يمكن للمدير إدارة حالة الانتساب وربطه بعضوية المدرّس داخل الأكاديمية. إنشاء العضوية يتطلب انتساباً فعّالاً ودوراً تعليمياً، ولا يغيّر عضوية موجودة بدور آخر أو حالة موقوفة.'),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
        if (_message != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
        Text('الانتسابات المطابقة: $_totalCount'),
        const SizedBox(height: 12),
        TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _load(requestedPage: 1),
          decoration: InputDecoration(
            labelText: 'بحث باسم المدرّس أو الأكاديمية أو معرّف المستخدم',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'تطبيق البحث',
              onPressed: _loading ? null : () => _load(requestedPage: 1),
              icon: const Icon(Icons.filter_alt_outlined),
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: _statusFilter,
          decoration: const InputDecoration(
            labelText: 'تصفية حسب الحالة',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('كل الحالات الفعّالة والموقوفة')),
            DropdownMenuItem(value: 'active', child: Text('الفعّالة فقط')),
            DropdownMenuItem(value: 'suspended', child: Text('الموقوفة فقط')),
          ],
          onChanged: _loading ? null : (value) {
            if (value == null) return;
            setState(() => _statusFilter = value);
            _load(requestedPage: 1);
          },
        ),
        if (!_loading && _items.isEmpty && _error == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد انتسابات فعّالة أو موقوفة.'))),
        for (final item in _items) _card(item),
        if (_totalCount > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _loading || _page <= 1 ? null : () => _load(requestedPage: _page - 1),
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('السابق'),
                ),
                const SizedBox(width: 16),
                Text('صفحة $_page من ${(_totalCount / _pageSize).ceil()}'),
                const SizedBox(width: 16),
                OutlinedButton.icon(
                  onPressed: _loading || _page * _pageSize >= _totalCount
                      ? null : () => _load(requestedPage: _page + 1),
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('التالي'),
                ),
              ],
            ),
          ),
      ]),
    ),
  );
}
