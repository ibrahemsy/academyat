import 'package:flutter/material.dart';

/// UI-first recovery journey. Submission remains local until a secure
/// password-reset endpoint and email delivery provider are available.
class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  int _step = 0;
  bool _completed = false;
  bool _obscurePassword = true;
  bool _obscureConfirmation = true;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'أدخل البريد الإلكتروني.';
    final match = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+').firstMatch(email);
    if (match == null || match.end != email.length) return 'أدخل بريداً إلكترونياً صحيحاً.';
    return null;
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      if (_step < 2) {
        _step++;
      } else {
        _completed = true;
      }
    });
  }

  Widget _stepHeader(BuildContext context) {
    const labels = ['البريد الإلكتروني', 'رمز التحقق', 'كلمة المرور الجديدة'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var index = 0; index < labels.length; index++) ...[
              Expanded(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: index <= _step
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      foregroundColor: index <= _step
                          ? Theme.of(context).colorScheme.onPrimary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      child: Text('${index + 1}'),
                    ),
                    const SizedBox(height: 6),
                    Text(labels[index], textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              if (index != labels.length - 1)
                Expanded(child: Divider(
                  color: index < _step ? Theme.of(context).colorScheme.primary : null,
                  thickness: 2,
                )),
            ],
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _currentStep() {
    switch (_step) {
      case 0:
        return TextFormField(
          key: const ValueKey('forgot-password-email'),
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'البريد الإلكتروني',
            prefixIcon: Icon(Icons.email_outlined),
            border: OutlineInputBorder(),
          ),
          validator: _validateEmail,
        );
      case 1:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('أدخل رمز التحقق المكوّن من 6 أرقام.'),
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('forgot-password-code'),
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'رمز التحقق',
                prefixIcon: Icon(Icons.password_outlined),
                border: OutlineInputBorder(),
                counterText: '',
              ),
              validator: (value) {
                final code = value?.trim() ?? '';
                final match = RegExp(r'^\d{6}').firstMatch(code);
                if (match == null || match.end != code.length) {
                  return 'أدخل رمزاً مكوّناً من 6 أرقام.';
                }
                return null;
              },
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('إعادة الإرسال غير مفعّلة قبل ربط خدمة البريد.')),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة إرسال الرمز'),
              ),
            ),
          ],
        );
      default:
        return Column(
          children: [
            TextFormField(
              key: const ValueKey('forgot-password-new'),
              controller: _password,
              obscureText: _obscurePassword,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
              validator: (value) {
                if ((value ?? '').length < 12) return 'استخدم 12 محرفاً على الأقل.';
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const ValueKey('forgot-password-confirm'),
              controller: _confirmPassword,
              obscureText: _obscureConfirmation,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'تأكيد كلمة المرور الجديدة',
                prefixIcon: const Icon(Icons.lock_reset_outlined),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscureConfirmation = !_obscureConfirmation),
                  icon: Icon(_obscureConfirmation ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
              validator: (value) => value != _password.text
                  ? 'كلمتا المرور غير متطابقتين.'
                  : null,
            ),
          ],
        );
    }
  }

  String get _buttonLabel => switch (_step) {
    0 => 'متابعة وإرسال طلب الاستعادة',
    1 => 'التحقق من الرمز',
    _ => 'تأكيد كلمة المرور الجديدة',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استعادة كلمة المرور')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const CircleAvatar(
                  radius: 34,
                  child: Icon(Icons.lock_reset_outlined, size: 34),
                ),
                const SizedBox(height: 18),
                Text(
                  _completed ? 'اكتملت معاينة الاستعادة' : 'استعد الوصول إلى حسابك',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'مسار الاستعادة يتكون من ثلاث خطوات: البريد الإلكتروني، رمز التحقق، ثم تعيين كلمة مرور جديدة.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline),
                        SizedBox(width: 8),
                        Expanded(child: Text(
                          'هذه معاينة واجهة فقط. لا يتم إرسال بريد أو إصدار رمز أو تغيير كلمة المرور قبل ربط خدمة الاستعادة الآمنة بالخادم.',
                        )),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                if (!_completed) ...[
                  _stepHeader(context),
                  Form(
                    key: _formKey,
                    child: _currentStep(),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    key: const ValueKey('forgot-password-submit'),
                    onPressed: _continue,
                    child: Text(_buttonLabel),
                  ),
                  if (_step > 0)
                    TextButton(
                      onPressed: () => setState(() => _step--),
                      child: const Text('العودة إلى الخطوة السابقة'),
                    ),
                ] else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          const Icon(Icons.check_circle_outline, size: 44),
                          const SizedBox(height: 10),
                          const Text('اكتملت معاينة خطوات الاستعادة محلياً.'),
                          const SizedBox(height: 8),
                          Text('الحساب: ${_email.text.trim()}'),
                          const SizedBox(height: 8),
                          const Text('لم يتم تغيير كلمة المرور الفعلية.'),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            child: const Text('العودة إلى تسجيل الدخول'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
).hasMatch(value?.trim() ?? '')) {
                  return 'أدخل رمزاً مكوّناً من 6 أرقام.';
                }
                return null;
              },
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('إعادة الإرسال غير مفعّلة قبل ربط خدمة البريد.')),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة إرسال الرمز'),
              ),
            ),
          ],
        );
      default:
        return Column(
          children: [
            TextFormField(
              key: const ValueKey('forgot-password-new'),
              controller: _password,
              obscureText: _obscurePassword,
              autofillHints: const [AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: 'كلمة المرور الجديدة',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
              validator: (value) {
                if ((value ?? '').length < 12) return 'استخدم 12 محرفاً على الأقل.';
                return null;
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              key: const ValueKey('forgot-password-confirm'),
              controller: _confirmPassword,
              obscureText: _obscureConfirmation,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'تأكيد كلمة المرور الجديدة',
                prefixIcon: const Icon(Icons.lock_reset_outlined),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscureConfirmation = !_obscureConfirmation),
                  icon: Icon(_obscureConfirmation ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                ),
              ),
              validator: (value) => value != _password.text
                  ? 'كلمتا المرور غير متطابقتين.'
                  : null,
            ),
          ],
        );
    }
  }

  String get _buttonLabel => switch (_step) {
    0 => 'متابعة وإرسال طلب الاستعادة',
    1 => 'التحقق من الرمز',
    _ => 'تأكيد كلمة المرور الجديدة',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استعادة كلمة المرور')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const CircleAvatar(
                  radius: 34,
                  child: Icon(Icons.lock_reset_outlined, size: 34),
                ),
                const SizedBox(height: 18),
                Text(
                  _completed ? 'اكتملت معاينة الاستعادة' : 'استعد الوصول إلى حسابك',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'مسار الاستعادة يتكون من ثلاث خطوات: البريد الإلكتروني، رمز التحقق، ثم تعيين كلمة مرور جديدة.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline),
                        SizedBox(width: 8),
                        Expanded(child: Text(
                          'هذه معاينة واجهة فقط. لا يتم إرسال بريد أو إصدار رمز أو تغيير كلمة المرور قبل ربط خدمة الاستعادة الآمنة بالخادم.',
                        )),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                if (!_completed) ...[
                  _stepHeader(context),
                  Form(
                    key: _formKey,
                    child: _currentStep(),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    key: const ValueKey('forgot-password-submit'),
                    onPressed: _continue,
                    child: Text(_buttonLabel),
                  ),
                  if (_step > 0)
                    TextButton(
                      onPressed: () => setState(() => _step--),
                      child: const Text('العودة إلى الخطوة السابقة'),
                    ),
                ] else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: [
                          const Icon(Icons.check_circle_outline, size: 44),
                          const SizedBox(height: 10),
                          const Text('اكتملت معاينة خطوات الاستعادة محلياً.'),
                          const SizedBox(height: 8),
                          Text('الحساب: ${_email.text.trim()}'),
                          const SizedBox(height: 8),
                          const Text('لم يتم تغيير كلمة المرور الفعلية.'),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            child: const Text('العودة إلى تسجيل الدخول'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
