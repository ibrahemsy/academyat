import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

typedef AcademyMembershipListLoader =
    Future<List<Map<String, dynamic>>> Function();

class AcademyMembershipsPage extends StatefulWidget {
  const AcademyMembershipsPage({
    required this.academyId,
    this.loadMembers,
    this.loadInvitations,
    super.key,
  });

  final String academyId;
  final AcademyMembershipListLoader? loadMembers;
  final AcademyMembershipListLoader? loadInvitations;

  @override
  State<AcademyMembershipsPage> createState() => _AcademyMembershipsPageState();
}

class _AcademyMembershipsPageState extends State<AcademyMembershipsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _members;
  late Future<List<Map<String, dynamic>>> _invitations;
  final _email = TextEditingController();
  final _search = TextEditingController();
  String _roleFilter = 'all';
  String _statusFilter = 'all';
  String _role = 'student';
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _members = _load();
    _invitations = _loadInvitations();
  }

  @override
  void dispose() {
    _email.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.loadMembers != null) return widget.loadMembers!();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/members',
      ),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة.');
    }
    if (response.statusCode == 403) {
      throw Exception('لا تملك صلاحية إدارة أعضاء هذه الأكاديمية.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الأعضاء (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الأعضاء غير صحيحة.');
    return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadInvitations() async {
    if (widget.loadInvitations != null) return widget.loadInvitations!();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final url = '$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/invitations';
    final response = await http.get(Uri.parse(url), headers: {'Authorization': 'Bearer ' + token}).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
    if (response.statusCode == 403) throw Exception('لا تملك صلاحية إدارة الدعوات.');
    if (response.statusCode != 200) throw Exception('تعذر تحميل الدعوات (HTTP ' + response.statusCode.toString() + ').');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدعوات غير صحيحة.');
    return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> _createInvitation() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (email.isEmpty) { setState(() => _message = 'أدخل البريد الإلكتروني لإنشاء الدعوة.'); return; }
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      if (!mounted) return;
      final url = '$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/invitations';
      final response = await http.post(Uri.parse(url),
        headers: {'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'role': _role, 'lifetimeDays': 7})).timeout(const Duration(seconds: 15));
      if (response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'pending_invitation_exists' ? 'توجد دعوة معلقة لهذا البريد بالفعل.' : 'تعذر إنشاء الدعوة (HTTP ' + response.statusCode.toString() + ').');
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final inviteToken = body['token']?.toString() ?? '';
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl, child: AlertDialog(
          title: const Text('تم إنشاء الدعوة'),
          content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('أرسل الرمز إلى ' + email + '. يظهر مرة واحدة فقط وتنتهي صلاحيته بعد 7 أيام.'),
            const SizedBox(height: 12), SelectableText(inviteToken, style: const TextStyle(fontFamily: 'monospace')),
            const SizedBox(height: 8), const Text('يجب أن يستخدم المدعو حساباً مؤكداً يحمل البريد نفسه لقبول الدعوة.'),
          ])),
          actions: [TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: inviteToken)); Navigator.pop(dialogContext); }, child: const Text('نسخ الرمز وإغلاق'))],
        )));
      if (!mounted) return;
      setState(() { _message = 'أُنشئت الدعوة. احفظ الرمز وشاركه مع المدعو.'; _invitations = _loadInvitations(); });
    } catch (e) { if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _resendInvitation(Map<String, dynamic> invitation) async {
    if (_busy) return;
    final id = invitation['id']?.toString() ?? '';
    if (id.isEmpty) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      if (!mounted) return;
      final url = '$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/invitations/' +
          Uri.encodeComponent(id) + '/resend';
      final response = await http.post(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'},
        body: jsonEncode({'lifetimeDays': 7}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'invitation_not_resendable'
            ? 'هذه الدعوة غير قابلة لإعادة الإرسال.'
            : 'تعذرت إعادة إصدار الدعوة (HTTP ' + response.statusCode.toString() + ').');
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final inviteToken = body['token']?.toString() ?? '';
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تم إصدار رمز دعوة جديد'),
          content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('أرسل الرمز الجديد إلى ' + (body['email']?.toString() ?? invitation['email']?.toString() ?? '') + '. أصبح الرمز السابق غير صالح.'),
            const SizedBox(height: 12),
            SelectableText(inviteToken, style: const TextStyle(fontFamily: 'monospace')),
          ])),
          actions: [TextButton(
            onPressed: () { Clipboard.setData(ClipboardData(text: inviteToken)); Navigator.pop(dialogContext); },
            child: const Text('نسخ الرمز وإغلاق'),
          )],
        ),
      ));
      if (!mounted) return;
      setState(() { _message = 'تم إصدار رمز جديد، والرمز السابق لم يعد صالحاً.'; _invitations = _loadInvitations(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _revokeInvitation(Map<String, dynamic> invitation) async {
    if (_busy) return;
    final id = invitation['id']?.toString() ?? '';
    if (id.isEmpty) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      if (!mounted) return;
      final url = '$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/invitations/' + Uri.encodeComponent(id) + '/revoke';
      final response = await http.post(Uri.parse(url), headers: {'Authorization': 'Bearer ' + token}).timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) throw Exception('تعذر إلغاء الدعوة (HTTP ' + response.statusCode.toString() + ').');
      if (!mounted) return;
      setState(() { _message = 'تم إلغاء الدعوة.'; _invitations = _loadInvitations(); });
    } catch (e) { if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _addMember() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _message = 'أدخل البريد.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول.');
      if (!mounted) return;
      final response = await http.put(
        Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/members',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'email': email, 'role': _role}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = switch (code) {
          'academy_or_user_not_found' =>
            'لم يتم العثور على الأكاديمية أو الحساب. يجب إنشاء حساب العضو أولاً.',
          'invalid_membership_role' => 'الدور المحدد غير صالح.',
          'invalid_membership_status' => 'حالة العضوية المحددة غير صالحة.',
          'last_active_academy_admin' =>
            'لا يمكن تغيير آخر مدير نشط في الأكاديمية.',
          _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString() ??
              'تعذر إضافة العضوية (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت إضافة العضوية بنجاح.';
        _members = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateMember(
    Map<String, dynamic> member, {required String role, required String status}) async {
    if (_busy) return;
    final email = member['email']?.toString() ?? '';
    if (email.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      if (!mounted) return;
      final response = await http.put(
        Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/members',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'email': email, 'role': role, 'status': status}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = switch (code) {
          'last_active_academy_admin' =>
            'لا يمكن إيقاف آخر مدير نشط في الأكاديمية. عيّن مديراً آخر أولاً.',
          'academy_or_user_not_found' => 'لم يعد حساب العضو أو الأكاديمية متاحاً.',
          _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString() ??
              'تعذر تحديث العضوية (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = status == 'active'
            ? 'تم تفعيل العضوية.'
            : status == 'suspended'
                ? 'تم تعليق العضوية.'
                : 'تم تحديث دور العضو.';
        _members = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('أعضاء ${widget.academyId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() { _members = _load(); _invitations = _loadInvitations(); }),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('إضافة عضو', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _email,
              decoration: const InputDecoration(
                labelText: 'بريد حساب موجود مسبقاً',
                helperText: 'يجب أن يكون للعضو حساب مسجل في المنصة.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _role,
              decoration: const InputDecoration(labelText: 'الدور', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'student', child: Text('طالب')),
                DropdownMenuItem(value: 'instructor', child: Text('مدرّس')),
                DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
              ],
              onChanged: (v) => setState(() => _role = v ?? 'student'),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _addMember,
              child: const Text('إضافة'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _busy ? null : _createInvitation, icon: const Icon(Icons.mail_outline), label: const Text('إنشاء دعوة وإظهار الرمز')),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!),
            ],
            const Divider(height: 32),
            Row(children: [Expanded(child: Text('دعوات الأكاديمية', style: Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip: 'تحديث الدعوات', onPressed: _busy ? null : () => setState(() { _invitations = _loadInvitations(); }), icon: const Icon(Icons.refresh))]),
            FutureBuilder<List<Map<String, dynamic>>>(future: _invitations, builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const LinearProgressIndicator();
              if (snapshot.hasError) return Text(snapshot.error.toString().replaceFirst('Exception: ', ''));
              final invitations = snapshot.data ?? [];
              if (invitations.isEmpty) return const Text('لا توجد دعوات مسجلة.');
              return Column(children: invitations.map((invite) => Card(child: ListTile(
                leading: const Icon(Icons.mail_outline), title: Text(invite['email']?.toString() ?? '—'),
                subtitle: Text((invite['role'] ?? '') .toString() + ' • ' + (invite['status'] ?? '').toString() + ' • ينتهي: ' + (invite['expiresAt'] ?? '').toString()),
                trailing: Wrap(children: [
                  if (invite['status'] == 'pending' || invite['status'] == 'expired')
                    IconButton(
                      tooltip: 'إصدار رمز جديد',
                      onPressed: _busy ? null : () => _resendInvitation(invite),
                      icon: const Icon(Icons.refresh),
                    ),
                  if (invite['status'] == 'pending')
                    IconButton(
                      tooltip: 'إلغاء الدعوة',
                      onPressed: _busy ? null : () => _revokeInvitation(invite),
                      icon: const Icon(Icons.cancel_outlined),
                    ),
                ]),
              ))).toList());
            }),
            const Divider(height: 32),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _members,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Column(
                    children: [
                      Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                      if (snapshot.error.toString().contains('انتهت الجلسة') ||
                          snapshot.error.toString().contains('سجّل الدخول'))
                        TextButton(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                            );
                            setState(() { _members = _load(); });
                          },
                          child: const Text('تسجيل الدخول'),
                        ),
                    ],
                  );
                }
                final list = snapshot.data ?? [];
                final filtered = list.where((member) {
                  final query = _search.text.trim().toLowerCase();
                  final email = member['email']?.toString().toLowerCase() ?? '';
                  final userId = member['userId']?.toString().toLowerCase() ?? '';
                  final roleMatches = _roleFilter == 'all' || member['role']?.toString() == _roleFilter;
                  final statusMatches = _statusFilter == 'all' || member['status']?.toString() == _statusFilter;
                  return roleMatches && statusMatches &&
                      (query.isEmpty || email.contains(query) || userId.contains(query));
                }).toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('إدارة الأعضاء (' + filtered.length.toString() + ' من ' + list.length.toString() + ')',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'بحث بالبريد أو معرّف الحساب',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: DropdownButtonFormField<String>(
                        value: _roleFilter,
                        decoration: const InputDecoration(labelText: 'الدور', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('كل الأدوار')),
                          DropdownMenuItem(value: 'student', child: Text('طلاب')),
                          DropdownMenuItem(value: 'instructor', child: Text('مدرسون')),
                          DropdownMenuItem(value: 'academy_admin', child: Text('مديرو الأكاديمية')),
                        ],
                        onChanged: (value) => setState(() => _roleFilter = value ?? 'all'),
                      )),
                      const SizedBox(width: 8),
                      Expanded(child: DropdownButtonFormField<String>(
                        value: _statusFilter,
                        decoration: const InputDecoration(labelText: 'الحالة', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('كل الحالات')),
                          DropdownMenuItem(value: 'active', child: Text('نشط')),
                          DropdownMenuItem(value: 'pending', child: Text('بانتظار التفعيل')),
                          DropdownMenuItem(value: 'suspended', child: Text('معلّق')),
                          DropdownMenuItem(value: 'revoked', child: Text('ملغى')),
                        ],
                        onChanged: (value) => setState(() => _statusFilter = value ?? 'all'),
                      )),
                    ]),
                    const SizedBox(height: 8),
                    if (filtered.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد عضويات تطابق البحث والتصفية.')),
                    ...filtered.map((m) => Card(
                            child: ListTile(
                              title: Text(m['email']?.toString() ?? m['userId']?.toString() ?? '—'),
                              subtitle: Text('${m['role'] ?? ''} • ${m['status'] ?? ''}'),
                              trailing: PopupMenuButton<String>(
                                tooltip: 'إدارة العضوية',
                                enabled: !_busy,
                                onSelected: (action) {
                                  final parts = action.split('|');
                                  final role = parts.length == 2 ? parts[1] : m['role']?.toString() ?? 'student';
                                  final status = parts.first == 'role'
                                      ? m['status']?.toString() ?? 'active'
                                      : parts.first;
                                  _updateMember(m, role: role, status: status);
                                },
                                itemBuilder: (context) => [
                                  if (m['status']?.toString() != 'active')
                                    const PopupMenuItem(
                                      value: 'active',
                                      child: Text('تفعيل العضوية'),
                                    ),
                                  if (m['status']?.toString() == 'active')
                                    const PopupMenuItem(
                                      value: 'suspended',
                                      child: Text('تعليق العضوية'),
                                    ),
                                  const PopupMenuDivider(),
                                  if (m['role']?.toString() != 'student')
                                    const PopupMenuItem(value: 'role|student', child: Text('تغيير الدور إلى طالب')),
                                  if (m['role']?.toString() != 'instructor')
                                    const PopupMenuItem(value: 'role|instructor', child: Text('تغيير الدور إلى مدرّس')),
                                  if (m['role']?.toString() != 'academy_admin')
                                    const PopupMenuItem(value: 'role|academy_admin', child: Text('تغيير الدور إلى مدير أكاديمية')),
                                ],
                              ),
                            ),
                          ))
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
