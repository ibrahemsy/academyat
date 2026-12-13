import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class AcademyMembershipsPage extends StatefulWidget {
  const AcademyMembershipsPage({required this.academyId, super.key});

  final String academyId;

  @override
  State<AcademyMembershipsPage> createState() => _AcademyMembershipsPageState();
}

class _AcademyMembershipsPageState extends State<AcademyMembershipsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _members;
  final _email = TextEditingController();
  String _role = 'student';
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _members = _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async {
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
              onPressed: () => setState(() => _members = _load()),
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
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!),
            ],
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
                            setState(() => _members = _load());
                          },
                          child: const Text('تسجيل الدخول'),
                        ),
                    ],
                  );
                }
                final list = snapshot.data ?? [];
                if (list.isEmpty) return const Text('لا يوجد أعضاء مسجلون في هذه الأكاديمية حتى الآن.');
                return Column(
                  children: list
                      .map((m) => Card(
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
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
