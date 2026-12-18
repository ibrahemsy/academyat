import 'package:flutter/material.dart';

import '../../services/auth_service.dart';

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.initialToken, this.authService});

  final String? initialToken;
  final AuthService? authService;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _token = TextEditingController();
  final _password = TextEditingController();
  late final AuthService _auth;
  bool _busy = false;
  bool _requestSent = false;
  bool _resetComplete = false;
  bool _showPassword = false;
  String? _error;

  bool get _hasResetToken => _token.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _auth = widget.authService ?? AuthService();
    final queryToken = Uri.base.queryParameters['token'];
    _token.text = widget.initialToken ?? queryToken ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    _token.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _requestReset() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.requestPasswordReset(email: _email.text);
      if (!mounted) return;
      setState(() => _requestSent = true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmReset() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _auth.confirmPasswordReset(
        token: _token.text,
        newPassword: _password.text,
      );
      if (!mounted) return;
      setState(() => _resetComplete = true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasToken = _hasResetToken;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استعادة كلمة المرور')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.lock_reset_outlined,
                        size: 56,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 20),
                      Text(
                        hasToken ? 'تعيين كلمة مرور جديدة' : 'استعادة الوصول إلى حسابك',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        hasToken
                            ? 'أدخل كلمة مرور جديدة. رابط الاستعادة صالح لمدة 30 دقيقة ويُستخدم مرة واحدة.'
                            : 'أدخل البريد الإلكتروني المرتبط بحسابك. إذا كان الحساب نشطاً فستصلك رسالة تحتوي على رابط آمن.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      if (_resetComplete) ...[
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'تم تغيير كلمة المرور بنجاح. يمكنك الآن تسجيل الدخول باستخدام كلمة المرور الجديدة. تم إنهاء الجلسات السابقة.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ] else if (hasToken) ...[
                        TextFormField(
                          controller: _token,
                          decoration: const InputDecoration(
                            labelText: 'رمز الاستعادة',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) => (value == null || value.trim().isEmpty)
                              ? 'رمز الاستعادة مطلوب'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          obscureText: !_showPassword,
                          decoration: InputDecoration(
                            labelText: 'كلمة المرور الجديدة',
                            helperText: '12 محرفاً على الأقل',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _showPassword = !_showPassword),
                              icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
                            ),
                          ),
                          validator: (value) => (value == null || value.length < 12)
                              ? 'كلمة المرور يجب أن تتكون من 12 محرفاً على الأقل'
                              : null,
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _confirmReset,
                          child: _busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('تأكيد كلمة المرور الجديدة'),
                        ),
                      ] else ...[
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(
                            labelText: 'البريد الإلكتروني',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (value) {
                            final email = value?.trim() ?? '';
                            if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
                              return 'أدخل بريداً إلكترونياً صحيحاً';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: (_busy || _requestSent) ? null : _requestReset,
                          icon: const Icon(Icons.send_outlined),
                          label: _busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('إرسال رابط الاستعادة'),
                        ),
                        if (_requestSent) ...[
                          const SizedBox(height: 16),
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'إذا كان البريد مرتبطاً بحساب نشط، فستصلك رسالة برابط صالح لمدة 30 دقيقة. تحقق أيضاً من مجلد البريد غير المرغوب فيه.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => setState(() => _requestSent = false),
                            child: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ],
                      if (!_resetComplete && _error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: 20),
                      TextButton.icon(
                        onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_forward),
                        label: const Text('العودة إلى تسجيل الدخول'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
