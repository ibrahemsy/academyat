import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/guest_mode.dart';
import 'forgot_password_page.dart';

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

  bool _registerMode = false;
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
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _auth.registerStudent(
        email: _email.text,
        password: _password.text,
        displayName: _displayName.text,
        academyId: _academyId.text.trim().isEmpty ? null : _academyId.text.trim(),
      );
      GuestMode.leave();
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
                if (_checkingSession) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  const Text('جارٍ التحقق من الجلسة السابقة…'),
                  const SizedBox(height: 24),
                ],
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                if (_registerMode) ...[
                  TextField(
                    controller: _displayName,
                    decoration: const InputDecoration(
                      labelText: 'الاسم المعروض',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _academyId,
                    decoration: const InputDecoration(
                      labelText: 'رمز الأكاديمية',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.school_outlined),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                TextField(
                  controller: _password,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _registerMode ? _register() : _login(),
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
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
