import 'package:flutter/material.dart';

/// Password recovery is intentionally unavailable until the API has a
/// single-use, expiring reset challenge and a configured email delivery
/// provider. Never simulate verification or claim that a password changed.
class ForgotPasswordPage extends StatelessWidget {
  const ForgotPasswordPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استعادة كلمة المرور')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.lock_reset_outlined,
                    size: 56,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'استعادة كلمة المرور غير متاحة حالياً',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'لم يتم ربط خدمة إرسال رسائل الاستعادة والتحقق من الرموز بالخادم بعد. لذلك لن نطلب منك رمزاً غير صالح، ولن نعرض نجاحاً وهمياً أو ندّعي تغيير كلمة المرور.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'يمكنك استخدام تغيير كلمة المرور من داخل الحساب إذا كنت تستطيع تسجيل الدخول. أما نسيان كلمة المرور فيحتاج إلى إكمال واجهة API، وتخزين رمز أحادي الاستخدام ومحدد الصلاحية، وربط مزود بريد إلكتروني، ثم اختبار المسار كاملاً.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_forward),
                    label: const Text('العودة إلى تسجيل الدخول'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
