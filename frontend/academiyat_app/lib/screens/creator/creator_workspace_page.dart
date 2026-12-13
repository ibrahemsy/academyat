import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class CreatorWorkspacePage extends StatefulWidget {
  const CreatorWorkspacePage({super.key});

  @override
  State<CreatorWorkspacePage> createState() => _CreatorWorkspacePageState();
}

class _CreatorWorkspacePageState extends State<CreatorWorkspacePage> {
  final _auth = AuthService();
  final _slug = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _message;
  bool _messageIsError = false;
  Map<String, dynamic>? _workspace;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slug.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول أولاً.');
      }
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/creator/workspace'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }
      if (response.statusCode == 404) {
        setState(() {
          _workspace = null;
          _loading = false;
        });
        return;
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل مساحة المنشئ (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final map = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
      _slug.text = map['slug']?.toString() ?? '';
      setState(() {
        _workspace = map;
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    if (_saving) return;
    final slug = _slug.text.trim();
    if (slug.isEmpty) {
      setState(() {
        _message = 'أدخل اسم الصفحة (slug).';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/workspace'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'slug': slug}),
      ).timeout(const Duration(seconds: 15));
      final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final code = body is Map ? body['code']?.toString() : null;
        final msg = switch (code) {
          'workspace_already_exists' => 'لديك مساحة منشئ بالفعل.',
          'invalid_slug_format' => 'اسم الصفحة يجب أن يكون أحرفاً إنجليزية صغيرة وأرقاماً وشرطات.',
          'slug_or_workspace_conflict' => 'اسم الصفحة مستخدم مسبقاً.',
          _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString() ??
              'تعذر إنشاء المساحة (HTTP ${response.statusCode})',
        };
        throw Exception(msg);
      }
      setState(() {
        _message = 'تم إنشاء مساحة المنشئ.';
        _messageIsError = false;
      });
      await _load();
    } catch (e) {
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة منشئ المحتوى'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_workspace != null) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.verified_outlined),
                        title: Text('الصفحة: ${_workspace!['slug'] ?? '—'}'),
                        subtitle: Text('الحالة: ${_workspace!['status'] ?? '—'}'),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    const Text('ليس لديك مساحة منشئ بعد. أنشئ واحدة للبدء.'),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _slug,
                    decoration: const InputDecoration(
                      labelText: 'اسم الصفحة (slug)',
                      hintText: 'my-teaching-page',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_workspace == null)
                    FilledButton(
                      onPressed: _saving ? null : _create,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('إنشاء مساحة المنشئ'),
                    ),
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _messageIsError
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                      );
                      _load();
                    },
                    child: const Text('الحساب / تسجيل الدخول'),
                  ),
                ],
              ),
      ),
    );
  }
}
