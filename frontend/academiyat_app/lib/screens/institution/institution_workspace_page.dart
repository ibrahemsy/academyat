import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class InstitutionWorkspacePage extends StatefulWidget {
  const InstitutionWorkspacePage({this.loadInstitutions, super.key});

  /// Optional data source for deterministic previews and widget tests.
  final Future<List<Map<String, dynamic>>> Function()? loadInstitutions;

  @override
  State<InstitutionWorkspacePage> createState() => _InstitutionWorkspacePageState();
}

class _InstitutionWorkspacePageState extends State<InstitutionWorkspacePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _institutions;

  @override
  void initState() {
    super.initState();
    _institutions = _load();
  }

  Future<List<Map<String, dynamic>>> _load() {
    return widget.loadInstitutions?.call() ?? _loadFromApi();
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل المؤسسات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) {
      throw const FormatException('صيغة قائمة المؤسسات غير صحيحة');
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  String _displayName(Map<String, dynamic> institution) {
    final value = institution['displayName'];
    if (value is Map) {
      final localized = (value['ar'] ?? value['en'] ?? '').toString().trim();
      if (localized.isNotEmpty) return localized;
    } else if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return institution['legalName']?.toString() ??
        institution['slug']?.toString() ??
        institution['institutionId']?.toString() ??
        'مؤسسة تعليمية';
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
    if (mounted) setState(() => _institutions = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة إدارة المؤسسات'),
          actions: [
            IconButton(
              tooltip: 'تحديث المؤسسات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _institutions = _load()),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _institutions,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final message = snapshot.error
                  .toString()
                  .replaceFirst('Exception: ', '');
              final requiresAuthentication =
                  message.contains('سجّل الدخول') || message.contains('انتهت الجلسة');
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.account_balance_outlined, size: 44),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => setState(() => _institutions = _load()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                            if (requiresAuthentication)
                              OutlinedButton.icon(
                                onPressed: _openLogin,
                                icon: const Icon(Icons.login),
                                label: const Text('تسجيل الدخول'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.account_balance_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        'لا توجد عضويات مؤسسات لهذا الحساب.',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'ستظهر هنا المؤسسات التي تمت إضافتك إليها من المدير العام أو مالك المؤسسة.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'المؤسسات التي تنتمي إليها',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final institution in list)
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.account_balance_outlined),
                      ),
                      title: Text(_displayName(institution)),
                      subtitle: Text(
                        '${institution['legalName'] ?? institution['slug'] ?? ''} • '
                        '${institution['role'] ?? ''} • '
                        '${institution['institutionStatus'] ?? ''}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () {
                        final id = institution['institutionId']?.toString() ?? '';
                        if (id.isEmpty) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => InstitutionDetailPage(
                              institutionId: id,
                              institutionName: _displayName(institution),
                              role: institution['role']?.toString() ?? '',
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class InstitutionDetailPage extends StatefulWidget {
  const InstitutionDetailPage({
    required this.institutionId,
    required this.institutionName,
    required this.role,
    super.key,
  });

  final String institutionId;
  final String institutionName;
  final String role;

  @override
  State<InstitutionDetailPage> createState() => _InstitutionDetailPageState();
}

class _InstitutionDetailPageState extends State<InstitutionDetailPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _members;
  late Future<List<Map<String, dynamic>>> _academies;

  bool get _canManageMembers =>
      widget.role == 'institution_owner' || widget.role == 'institution_admin';

  bool get _canManageAcademies =>
      _canManageMembers || widget.role == 'institution_academic_manager';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _members = _loadCollection('members');
    _academies = _loadCollection('academies');
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  Future<List<Map<String, dynamic>>> _loadCollection(String collection) async {
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/$collection'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض هذه البيانات.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل البيانات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة البيانات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _send(String method, String path, {Map<String, dynamic>? body}) async {
    final token = await _token();
    final uri = Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/$path');
    final headers = {
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    late http.Response response;
    switch (method) {
      case 'PUT':
        response = await http.put(uri, headers: headers, body: jsonEncode(body));
        break;
      case 'DELETE':
        response = await http.delete(uri, headers: headers);
        break;
      default:
        throw StateError('Unsupported institution request method');
    }
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var code = 'تعذر تنفيذ العملية (HTTP ${response.statusCode})';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['code'] != null) code = decoded['code'].toString();
      } catch (_) {}
      throw Exception(code);
    }
  }

  Future<void> _showMessage(String message, {bool error = false}) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? Colors.red.shade700 : null),
    );
  }

  Future<void> _addMember() async {
    final email = TextEditingController();
    var role = 'institution_academic_manager';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة عضو للمؤسسة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: role,
                decoration: const InputDecoration(labelText: 'الصلاحية'),
                items: const [
                  DropdownMenuItem(value: 'institution_admin', child: Text('مدير مؤسسة')),
                  DropdownMenuItem(value: 'institution_academic_manager', child: Text('مدير أكاديمي')),
                  DropdownMenuItem(value: 'institution_finance', child: Text('مسؤول مالي')),
                  DropdownMenuItem(value: 'institution_viewer', child: Text('مطّلع')),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => role = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {'email': email.text.trim(), 'role': role}),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    email.dispose();
    if (result == null || result['email']!.isEmpty) return;
    try {
      await _send('PUT', 'members', body: result);
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('تمت إضافة العضو.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _revokeMember(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    if (memberId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('سحب عضوية العضو'),
        content: Text('هل تريد سحب عضوية ${member['email']}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('سحب العضوية')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'members/${Uri.encodeComponent(memberId)}');
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('تم سحب العضوية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _linkAcademy() async {
    final academyId = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ربط أكاديمية بالمؤسسة'),
        content: TextField(
          controller: academyId,
          decoration: const InputDecoration(labelText: 'معرّف الأكاديمية'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, academyId.text.trim()),
            child: const Text('ربط'),
          ),
        ],
      ),
    );
    academyId.dispose();
    if (result == null || result.isEmpty) return;
    try {
      await _send('PUT', 'academies/${Uri.encodeComponent(result)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم ربط الأكاديمية بالمؤسسة.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _unlinkAcademy(Map<String, dynamic> academy) async {
    final academyId = academy['academyId']?.toString() ?? '';
    if (academyId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('فك ارتباط الأكاديمية'),
        content: Text('هل تريد فك ارتباط الأكاديمية $academyId؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('فك الارتباط')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'academies/${Uri.encodeComponent(academyId)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم فك ارتباط الأكاديمية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  String _name(dynamic value, String fallback) {
    if (value is Map) {
      final name = (value['ar'] ?? value['en'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    }
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return fallback;
  }

  Widget _section({
    required String title,
    required Future<List<Map<String, dynamic>>> future,
    required Widget Function(Map<String, dynamic>) itemBuilder,
    Widget? action,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                if (action != null) action,
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Text(
                    snapshot.error.toString().replaceFirst('Exception: ', ''),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  );
                }
                final items = snapshot.data ?? [];
                if (items.isEmpty) return const Text('لا توجد سجلات حالياً.');
                return Column(children: items.map(itemBuilder).toList());
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.institutionName),
          actions: [
            IconButton(
              tooltip: 'تحديث البيانات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(_reload),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance, size: 36),
                title: Text(widget.institutionName),
                subtitle: Text('الصلاحية: ${widget.role}'),
              ),
            ),
            _section(
              title: 'أعضاء المؤسسة',
              future: _members,
              action: _canManageMembers
                  ? IconButton(
                      tooltip: 'إضافة عضو',
                      onPressed: _addMember,
                      icon: const Icon(Icons.person_add_alt_1),
                    )
                  : null,
              itemBuilder: (member) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(member['email']?.toString() ?? '—'),
                subtitle: Text('${member['role']} • ${member['status']}'),
                trailing: _canManageMembers && member['role'] != 'institution_owner'
                    ? IconButton(
                        tooltip: 'سحب العضوية',
                        icon: const Icon(Icons.person_remove_alt_1),
                        onPressed: () => _revokeMember(member),
                      )
                    : null,
              ),
            ),
            _section(
              title: 'الأكاديميات التابعة',
              future: _academies,
              action: _canManageAcademies
                  ? IconButton(
                      tooltip: 'ربط أكاديمية',
                      onPressed: _linkAcademy,
                      icon: const Icon(Icons.add_link),
                    )
                  : null,
              itemBuilder: (academy) {
                final id = academy['academyId']?.toString() ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.school_outlined),
                  title: Text(_name(academy['displayName'], id)),
                  subtitle: Text('$id • ${academy['stage']} • ${academy['status']}'),
                  trailing: _canManageAcademies
                      ? IconButton(
                          tooltip: 'فك ارتباط الأكاديمية',
                          icon: const Icon(Icons.link_off),
                          onPressed: () => _unlinkAcademy(academy),
                        )
                      : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
