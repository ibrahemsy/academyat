import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _auth = AuthService();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_current.text.isEmpty) {
      setState(() {
        _message = 'أدخل كلمة المرور الحالية.';
        _error = true;
      });
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() {
        _message = 'تأكيد كلمة المرور غير مطابق.';
        _error = true;
      });
      return;
    }
    if (_next.text.length < 8) {
      setState(() {
        _message = 'كلمة المرور الجديدة قصيرة جداً.';
        _error = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/change-password'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'currentPassword': _current.text,
          'newPassword': _next.text,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(switch (code) {
          'invalid_credentials' => 'كلمة المرور الحالية غير صحيحة.',
          'weak_password' => 'كلمة المرور الجديدة ضعيفة.',
          _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString() ??
              'تعذر تغيير كلمة المرور (HTTP ${response.statusCode})',
        });
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم تغيير كلمة المرور بنجاح.';
        _error = false;
        _current.clear();
        _next.clear();
        _confirm.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تغيير كلمة المرور')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextField(
              controller: _current,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الحالية',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'تأكيد كلمة المرور',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (_message != null)
              Text(
                _message!,
                style: TextStyle(
                  color: _error
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}
