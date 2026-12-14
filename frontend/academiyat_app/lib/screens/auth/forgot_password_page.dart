import 'package:flutter/material.dart';

/// UI-first password recovery preview. The API workflow is intentionally not
/// invoked until the platform's authentication integration phase.
class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _submitted = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _submitted = true);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استعادة كلمة المرور')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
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
                  'هل نسيت كلمة المرور؟',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'أدخل البريد الإلكتروني المرتبط بحسابك لعرض خطوة استعادة كلمة المرور.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                Form(
                  key: _formKey,
                  child: TextFormField(
                    key: const ValueKey('forgot-password-email'),
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني',
                      prefixIcon: Icon(Icons.email_outlined),
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty) return 'أدخل البريد الإلكتروني.';
                      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                        return 'أدخل بريداً إلكترونياً صحيحاً.';
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('forgot-password-submit'),
                  onPressed: _submit,
                  child: const Text('متابعة الاستعادة'),
                ),
                if (_submitted) ...[
                  const SizedBox(height: 16),
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: const Padding(
                      padding: EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle_outline),
                              SizedBox(width: 8),
                              Expanded(child: Text('تم التحقق من صيغة البريد الإلكتروني')),
                            ],
                          ),
                          SizedBox(height: 8),
                          Text(
                            'هذه معاينة محلية لواجهة الاستعادة. لم يتم إرسال بريد أو طلب رمز تحقق؛ سيتم تفعيل الإرسال عند ربط خدمة المصادقة.',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('العودة إلى تسجيل الدخول'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
