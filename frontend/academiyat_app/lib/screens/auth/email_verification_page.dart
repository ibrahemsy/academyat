import 'package:flutter/material.dart';
import '../../services/auth_service.dart';

class EmailVerificationPage extends StatefulWidget {
  const EmailVerificationPage({
    this.initialEmail,
    this.initialToken,
    this.authService,
    this.onComplete,
    super.key,
  });

  final String? initialEmail;
  final String? initialToken;
  final AuthService? authService;
  final WidgetBuilder? onComplete;

  @override
  State<EmailVerificationPage> createState() => _EmailVerificationPageState();
}

class _EmailVerificationPageState extends State<EmailVerificationPage> {
  late final AuthService _auth;
  late final TextEditingController _email;
  bool _busy = false;
  bool _confirmed = false;
  String? _notice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _auth = widget.authService ?? AuthService();
    _email = TextEditingController(text: widget.initialEmail ?? '');
    final token = widget.initialToken?.trim() ?? '';
    if (token.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _confirm(token));
    }
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    if (_busy) return;
    final email = _email.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _error = 'أدخل عنوان بريد إلكتروني صحيحاً.';
        _notice = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await _auth.requestEmailVerification(email: email);
      if (!mounted) return;
      setState(() {
        _notice = result['message']?.toString() ??
            'إذا كان البريد مرتبطاً بحساب غير مفعّل، فستصلك رسالة تأكيد.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(String token) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _auth.confirmEmailVerification(token: token);
      if (!mounted) return;
      setState(() {
        _confirmed = true;
        _notice = 'تم تأكيد البريد الإلكتروني بنجاح. يمكنك الآن تسجيل الدخول.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('تأكيد البريد الإلكتروني')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Icon(Icons.mark_email_read_outlined, size: 56),
                  const SizedBox(height: 16),
                  Text(
                    _confirmed ? 'تم تفعيل البريد' : 'فعّل حساب MY ACADEMY',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'يجب تأكيد البريد الإلكتروني قبل تسجيل الدخول. رابط التأكيد صالح لمدة 24 ساعة ويُستخدم مرة واحدة.',
                    textAlign: TextAlign.center,
                  ),
                  if (!_confirmed) ...[
                    const SizedBox(height: 20),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : _request,
                      icon: const Icon(Icons.send_outlined),
                      label: const Text('إرسال رابط التأكيد أو إعادة إرساله'),
                    ),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 16),
                    const Center(child: CircularProgressIndicator()),
                  ],
                  if (_notice != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _notice!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).colorScheme.primary),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  if (_confirmed) ...[
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () {
                        final navigator = Navigator.of(context);
                        if (navigator.canPop()) {
                          navigator.pop(true);
                        } else if (widget.onComplete != null) {
                          navigator.pushReplacement(
                            MaterialPageRoute<void>(
                              builder: widget.onComplete!,
                            ),
                          );
                        }
                      },
                      child: const Text('العودة إلى تسجيل الدخول'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
