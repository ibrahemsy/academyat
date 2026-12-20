import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/guest_mode.dart';
import 'forgot_password_page.dart';
import 'email_verification_page.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.authService});

  /// Injectable authentication boundary for deterministic UI tests.
  final AuthService? authService;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late final AuthService _auth;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _displayName = TextEditingController();
  final _academyId = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _registerMode = false;
  bool _obscurePassword = true;
  bool _busy = false;
  bool _checkingSession = true;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _auth = widget.authService ?? AuthService();
    _checkExistingSession();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _displayName.dispose();
    _academyId.dispose();
    super.dispose();
  }

  Future<void> _checkExistingSession() async {
    try {
      final loggedIn = await _auth.isLoggedIn;
      if (!loggedIn) return;
      if (mounted) {
        setState(() {
          _notice = 'أنت مسجّل الدخول بالفعل.';
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _checkingSession = false);
    }
  }

  Future<void> _login() async {
    if (_busy || _checkingSession) return;
    if (_formKey.currentState?.validate() != true) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _auth.login(
        email: _email.text,
        password: _password.text,
      );
      GuestMode.leave();
      if (!mounted) return;
      setState(() => _notice = 'تم تسجيل الدخول بنجاح.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (_busy || _checkingSession) return;
    if (_displayName.text.trim().isEmpty) {
      setState(() => _error = 'أدخل الاسم المعروض.');
      return;
    }
    if (_academyId.text.trim().isEmpty) {
      setState(() => _error = 'رمز الأكاديمية مطلوب لإرسال طلب الانضمام.');
      return;
    }
    if (_formKey.currentState?.validate() != true) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final registration = await _auth.registerStudent(
        email: _email.text,
        password: _password.text,
        displayName: _displayName.text,
        academyId: _academyId.text.trim().isEmpty ? null : _academyId.text.trim(),
      );
      GuestMode.leave();
      if (registration['emailVerificationRequired'] == true) {
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => EmailVerificationPage(initialEmail: _email.text.trim()),
          ),
        );
        if (!mounted) return;
        setState(() {
          _registerMode = false;
          _notice = 'أكّد بريدك الإلكتروني ثم سجّل الدخول.';
        });
        return;
      }
      if (!mounted) return;
      setState(() => _notice = 'تم إنشاء الحساب.');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _continueAsGuest() {
    if (_busy || _checkingSession) return;
    GuestMode.enter();
    Navigator.of(context).pop(true);
  }

  Future<void> _logout() async {
    await _auth.logout();
    GuestMode.leave();
    if (mounted) {
      setState(() {
        _notice = 'تم تسجيل الخروج.';
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_registerMode ? 'إنشاء حساب' : 'تسجيل الدخول'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 22),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.centerRight,
                      end: Alignment.bottomLeft,
                      colors: [Color(0xFF173B68), Color(0xFF2457A7), Color(0xFF168C83)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.school_rounded, color: Colors.white, size: 30),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'أهلاً بك في أكاديميات',
                              style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                            ),
                            SizedBox(height: 5),
                            Text(
                              'سجّل دخولك لمتابعة تعلمك وإدارة مساحتك التعليمية.',
                              style: TextStyle(color: Colors.white70, height: 1.45),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (_checkingSession) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('جارٍ التحقق من الجلسة السابقة…'),
                  const SizedBox(height: 24),
                ],
                Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        validator: (value) {
                          final email = value?.trim() ?? '';
                          final match = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+').firstMatch(email);
                          if (email.isEmpty || match == null || match.end != email.length) {
                            return 'أدخل بريداً إلكترونياً صحيحاً.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      if (_registerMode) ...[
                        TextFormField(
                          controller: _displayName,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'الاسم المعروض',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (value) => (value?.trim().length ?? 0) < 2
                              ? 'أدخل الاسم المعروض.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _academyId,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'رمز الأكاديمية',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.school_outlined),
                          ),
                          validator: (value) => value == null || value.trim().isEmpty
                              ? 'رمز الأكاديمية مطلوب لإرسال طلب الانضمام.'
                              : null,
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: _password,
                        obscureText: _obscurePassword,
                        autofillHints: const [AutofillHints.password],
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _registerMode ? _register() : _login(),
                        decoration: InputDecoration(
                          labelText: 'كلمة المرور',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword ? 'إظهار كلمة المرور' : 'إخفاء كلمة المرور',
                            onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (value) {
                          final password = value ?? '';
                          if (password.isEmpty) return 'أدخل كلمة المرور.';
                          if (_registerMode && password.length < 12) {
                            return 'كلمة المرور يجب أن تتكون من 12 محرفاً على الأقل.';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
                if (_notice != null) ...[
                  const SizedBox(height: 12),
                  Text(_notice!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: (_busy || _checkingSession)
                      ? null
                      : (_registerMode ? _register : _login),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_registerMode ? 'إنشاء الحساب' : 'دخول'),
                ),
                TextButton(
                  onPressed: (_busy || _checkingSession)
                      ? null
                      : () => setState(() {
                            _registerMode = !_registerMode;
                            _error = null;
                            _notice = null;
                          }),
                  child: Text(_registerMode
                      ? 'لدي حساب بالفعل — تسجيل الدخول'
                      : 'إنشاء حساب أو الانضمام لأكاديمية'),
                ),
                if (!_registerMode)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: (_busy || _checkingSession)
                          ? null
                          : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const ForgotPasswordPage(),
                                ),
                              ),
                      child: const Text('نسيت كلمة المرور؟'),
                    ),
                  ),
                if (!_registerMode)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: (_busy || _checkingSession)
                          ? null
                          : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => EmailVerificationPage(
                                    initialEmail: _email.text.trim(),
                                  ),
                                ),
                              ),
                      child: const Text('إعادة إرسال رابط تأكيد البريد'),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: (_busy || _checkingSession) ? null : _continueAsGuest,
                  icon: const Icon(Icons.visibility_outlined),
                  label: const Text('الدخول كزائر واستكشاف التطبيق'),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'وضع الزائر يسمح بتصفح الأكاديميات والدورات فقط. التسجيل والشراء والصفحات الخاصة تتطلب حساباً.',
                    textAlign: TextAlign.center,
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : _logout,
                  child: const Text('تسجيل الخروج من هذا الجهاز'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
