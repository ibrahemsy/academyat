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
    final token = await _auth.readToken();
    if (token == null) throw Exception('سجّل الدخول أولاً.');
    final paths = [
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/members',
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/memberships',
    ];
    for (final path in paths) {
      final response = await http.get(
        Uri.parse(path),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        final list = decoded is List
            ? decoded
            : (decoded is Map ? decoded['members'] ?? decoded['memberships'] : null);
        if (list is List) {
          return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    }
    return const [];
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
      final token = await _auth.readToken();
      if (token == null) throw Exception('سجّل الدخول.');
      final response = await http.post(
        Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/members',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'email': email, 'role': _role}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception((body is Map ? body['code'] ?? body['title'] : null) ??
            'تعذر إضافة العضو (HTTP ${response.statusCode})');
      }
      setState(() {
        _message = 'تمت إضافة / دعوة العضو.';
        _members = _load();
      });
    } catch (e) {
      setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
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
                labelText: 'البريد الإلكتروني',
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
                if (list.isEmpty) return const Text('لا يوجد أعضاء أو الواجهة غير متاحة.');
                return Column(
                  children: list
                      .map((m) => Card(
                            child: ListTile(
                              title: Text(m['email']?.toString() ?? m['userId']?.toString() ?? '—'),
                              subtitle: Text('${m['role'] ?? ''} • ${m['status'] ?? ''}'),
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
