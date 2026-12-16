import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef ChangePasswordAction = Future<void> Function(
  String currentPassword,
  String newPassword,
);

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({this.changePassword, this.authService, super.key});

  final ChangePasswordAction? changePassword;
  final AuthService? authService;

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  late final AuthService _auth = widget.authService ?? AuthService();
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

  Future<void> _changePassword(String currentPassword, String newPassword) async {
    final action = widget.changePassword;
    if (action != null) {
      await action(currentPassword, newPassword);
      return;
    }
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً.');
    }
    final response = await http.post(
      Uri.parse('$apiBaseUrl/api/v1/auth/change-password'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      }),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      final code = body is Map ? body['code']?.toString() : null;
      throw Exception(switch (code) {
        'current_password_incorrect' => 'كلمة المرور الحالية غير صحيحة.',
        'weak_password' => 'كلمة المرور الجديدة ضعيفة.',
        'password_policy' => 'يجب أن تكون كلمة المرور بين 12 و256 محرفاً.',
        _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString() ??
            'تعذر تغيير كلمة المرور (HTTP ${response.statusCode})',
      });
    }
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
    if (_next.text.length < 12 || _next.text.length > 256) {
      setState(() {
        _message = 'يجب أن تكون كلمة المرور بين 12 و256 محرفاً.';
        _error = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await _changePassword(_current.text, _next.text);
      // The API revokes every refresh session after a password change.
      // Clear this device's local token pair as well, so the UI cannot keep
      // presenting a locally authenticated session that can no longer refresh.
      await _auth.clearToken();
      if (!mounted) return;
      setState(() {
        _message = 'تم تغيير كلمة المرور بنجاح. سجّل الدخول مجدداً.';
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
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                TextField(
                  controller: _current,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور الحالية',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _next,
                  obscureText: true,
                  autofillHints: const [AutofillHints.newPassword],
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
        ),
      ),
    );
  }
}
