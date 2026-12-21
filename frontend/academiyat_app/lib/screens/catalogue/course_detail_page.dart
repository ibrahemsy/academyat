import 'package:flutter/material.dart';
import '../../core/localized_content.dart';
import '../../models/pricing.dart';
import '../../services/auth_service.dart';
import '../../services/checkout_service.dart';
import '../../services/guest_mode.dart';
import '../auth/auth_page.dart';
import 'course_levels_page.dart';

List<String> courseVisibleLocales(Map<String, dynamic> course) {
  final profile = course['learningProfile'];
  if (profile is! Map) return const ['ar', 'tr', 'en'];

  List<String> readLocales(String key) {
    final value = profile[key];
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((locale) => locale.trim())
        .where((locale) => locale.isNotEmpty)
        .toList();
  }

  final bridgeLocales = readLocales('bridgeLocales').toSet();
  final configuredVisible = readLocales('visibleLanguages');
  final instructionLocales = readLocales('instructionLocales');
  final targetLocales = readLocales('targetLocales');
  final visible = configuredVisible.isNotEmpty
      ? configuredVisible
      : <String>[
          ...instructionLocales,
          ...targetLocales,
          if (profile['showBridgeLanguage'] != false) ...bridgeLocales,
        ];

  final filtered = visible
      .where((locale) =>
          profile['showBridgeLanguage'] != false || !bridgeLocales.contains(locale))
      .toSet()
      .toList(growable: false);
  final hasLanguageConfiguration = configuredVisible.isNotEmpty ||
      instructionLocales.isNotEmpty ||
      targetLocales.isNotEmpty ||
      bridgeLocales.isNotEmpty;
  if (filtered.isEmpty && !hasLanguageConfiguration) {
    return const ['ar', 'tr', 'en'];
  }
  return filtered;
}

class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({
    super.key,
    required this.academyId,
    required this.courseId,
    this.courseSummary,
    this.initialEnrollmentId,
  });

  final String academyId;
  final String courseId;
  final Map<String, dynamic>? courseSummary;
  final String? initialEnrollmentId;

  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  final _auth = AuthService();
  final _checkout = CheckoutService();

  bool _busy = false;
  String? _message;
  bool _messageIsError = false;
  String? _enrollmentId;

  @override
  void initState() {
    super.initState();
    _enrollmentId = widget.initialEnrollmentId;
  }

  Map<String, dynamic> get _course => widget.courseSummary ?? {};

  String _localizedValue(dynamic value) => localizedValueForLocales(
        value,
        _courseLocales,
      );

  String get _title {
    final title = _localizedValue(_course['title']);
    return title.isEmpty ? widget.courseId : title;
  }

  String get _description {
    for (final key in const ['description', 'summary', 'shortDescription']) {
      final value = _localizedValue(_course[key]);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String? _metadataLabel(String key, String label) {
    final value = _localizedValue(_course[key]);
    return value.isEmpty ? null : '$label: $value';
  }

  List<String> get _courseLocales => courseVisibleLocales(_course);

  Future<void> _ensureLoggedIn() async {
    if (await _auth.isLoggedIn) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
  }

  Future<void> _startFlow() async {
    if (_busy || _enrollmentId != null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (GuestMode.isEnabled) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AuthPage()),
        );
        if (!mounted) return;
        if (GuestMode.isEnabled) {
          setState(() {
            _message = 'أنت في وضع الزائر. سجّل الدخول للمتابعة بالتسجيل أو الشراء.';
            _messageIsError = true;
          });
          return;
        }
      }
      await _ensureLoggedIn();
      if (!mounted) return;
      final loggedIn = await _auth.isLoggedIn;
      if (!mounted) return;
      if (!loggedIn) {
        setState(() {
          _message = 'يجب تسجيل الدخول أولاً.';
          _messageIsError = true;
        });
        return;
      }

      if (isExplicitlyFreeCoursePricing(_course)) {
        final id = await _checkout.enroll(
          academyId: widget.academyId,
          courseId: widget.courseId,
        );
        if (!mounted) return;
        setState(() {
          _enrollmentId = id;
          _message = 'تم تسجيلك في الدورة بنجاح.';
          _messageIsError = false;
        });
        return;
      }

      if (!hasValidPaidCoursePricing(_course)) {
        setState(() {
          _message = 'تسعير هذه الدورة غير مكتمل أو غير صالح.';
          _messageIsError = true;
        });
        return;
      }

      final payment = await _showPaymentDialog();
      if (payment == null || !mounted) return;

      if (payment['method'] == 'wallet') {
        final walletResult = await _checkout.requestWalletCheckout(
          academyId: widget.academyId,
          courseId: widget.courseId,
        );
        if (!mounted) return;
        setState(() {
          _enrollmentId = walletResult['enrollmentId']?.toString();
          final balance = walletResult['balanceAfterMinor'];
          final currency = walletResult['currencyCode']?.toString() ?? '';
          _message = balance is num
              ? 'تم الدفع من المحفظة وتفعيل تسجيلك بنجاح. الرصيد المتبقي: ${formatMinorAmount(balance.toInt(), currency)}.'
              : 'تم الدفع من المحفظة وتفعيل تسجيلك بنجاح.';
          _messageIsError = false;
        });
        return;
      }

      final result = await _checkout.requestManualPayment(
        academyId: widget.academyId,
        courseId: widget.courseId,
        method: payment['method']!,
        evidence: payment['evidence']!,
      );

      if (!mounted) return;
      setState(() {
        _message =
            'تم إرسال طلب الدفع بنجاح. رقم الطلب: ${result['orderId'] ?? result['id'] ?? '—'}. انتظر مراجعة الأكاديمية.';
        _messageIsError = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, String>?> _showPaymentDialog() async {
    final methodCtrl = TextEditingController(text: 'sham_cash');
    final evidenceCtrl = TextEditingController();

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('طريقة الدفع أو الشراء'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: methodCtrl.text,
                decoration: const InputDecoration(
                  labelText: 'طريقة الدفع',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'wallet',
                    child: Text('الدفع من رصيد المحفظة'),
                  ),
                  DropdownMenuItem(value: 'sham_cash', child: Text('شام كاش')),
                  DropdownMenuItem(value: 'in_person', child: Text('الدفع الحضوري في الأكاديمية')),
                ],
                onChanged: (value) {
                  if (value != null) methodCtrl.text = value;
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: evidenceCtrl,
                decoration: const InputDecoration(
                  labelText: 'مرجع التحويل / رقم العملية (إلزامي لشام كاش)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final method = methodCtrl.text.trim();
                final evidence = evidenceCtrl.text.trim();
                if (method.isEmpty || (method == 'sham_cash' && evidence.isEmpty)) return;
                Navigator.pop(ctx, {'method': method, 'evidence': evidence});
              },
              child: const Text('إرسال الطلب'),
            ),
          ],
        ),
      ),
    );
    methodCtrl.dispose();
    evidenceCtrl.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final isFree = isExplicitlyFreeCoursePricing(_course);
    final isPaid = hasValidPaidCoursePricing(_course);
    final net = netPayableMinor(_course);
    final currency = (_course['pricing'] is Map)
        ? (_course['pricing']['currencyCode']?.toString() ?? '')
        : '';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Container(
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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _title,
                          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, height: 1.35),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          'اكتشف محتوى الدورة وخيارات التسجيل والتعلّم.',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.45),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Icon(Icons.auto_stories_rounded, color: Colors.white, size: 38),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: const Color(0xFFE5EAF1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_balance_outlined, size: 19, color: Color(0xFF2457A7)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('الأكاديمية: ${widget.academyId}')),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      const Icon(Icons.tag_outlined, size: 19, color: Color(0xFF2457A7)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('رمز الدورة: ${widget.courseId}')),
                    ],
                  ),
                  if (_metadataLabel('category', 'التصنيف') case final category?) ...[
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(Icons.category_outlined, size: 19, color: Color(0xFF2457A7)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(category)),
                      ],
                    ),
                  ],
                  if (_metadataLabel('language', 'لغة الدورة') case final language?) ...[
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(Icons.language_outlined, size: 19, color: Color(0xFF2457A7)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(language)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (_description.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text('نبذة عن الدورة', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(_description, style: Theme.of(context).textTheme.bodyMedium),
            ],
            const SizedBox(height: 16),
            if (isFree)
              const Chip(label: Text('دورة مجانية'), avatar: Icon(Icons.money_off)),
            if (isPaid && net != null)
              Chip(
                label: Text('السعر: ${formatMinorAmount(net, currency)}'),
                avatar: const Icon(Icons.payments_outlined),
              ),
            if (!isFree && !isPaid)
              const Chip(
                label: Text('التسعير غير مكتمل'),
                avatar: Icon(Icons.warning_amber_outlined),
              ),
            const SizedBox(height: 24),
            if (_enrollmentId != null)
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.check_circle),
                  title: const Text('أنت مسجل في هذه الدورة'),
                  subtitle: Text('رقم التسجيل: $_enrollmentId'),
                ),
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
            OutlinedButton.icon(
              // A manual-payment request is not an enrollment. Keep course
              // content locked until the API confirms an active enrollment.
              onPressed: _enrollmentId == null
                  ? null
                  : () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CourseLevelsPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            enrollmentId: _enrollmentId,
                            courseTitle: _title,
                            locales: _courseLocales,
                          ),
                        ),
                      );
                    },
              icon: const Icon(Icons.list_alt),
              label: Text(
                _enrollmentId == null
                    ? 'تُفتح المستويات بعد اعتماد التسجيل'
                    : 'عرض المستويات والدروس',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: (_busy || _enrollmentId != null) ? null : _startFlow,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(isFree ? Icons.school : Icons.shopping_cart_checkout),
              label: Text(
                _enrollmentId != null
                    ? 'أنت مسجل بالفعل'
                    : isFree
                        ? 'التسجيل في الدورة'
                        : 'طلب شراء / دفع',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
