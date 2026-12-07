import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _purchaseStorage = FlutterSecureStorage();
const _subscriptionSuccessUrl = String.fromEnvironment(
  'ACADEMIYAT_SUBSCRIPTION_SUCCESS_URL',
);
const _subscriptionCancelUrl = String.fromEnvironment(
  'ACADEMIYAT_SUBSCRIPTION_CANCEL_URL',
);
const _purchaseApiUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class PlatformSubscriptionPurchasePage extends StatefulWidget {
  const PlatformSubscriptionPurchasePage({super.key});

  @override
  State<PlatformSubscriptionPurchasePage> createState() =>
      _PlatformSubscriptionPurchasePageState();
}

class _PlatformSubscriptionPurchasePageState
    extends State<PlatformSubscriptionPurchasePage> {
  final _currency = TextEditingController(text: 'USD');
  final _country = TextEditingController();
  final Map<String, String> _idempotencyKeys = {};
  List<Map<String, dynamic>> _plans = [];
  bool _loading = false;
  bool _checkoutStarted = false;
  String? _error;
  String? _buyingPlan;

  @override
  void initState() {
    super.initState();
    _loadPlans();
  }

  @override
  void dispose() {
    _currency.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _loadPlans() async {
    final currency = _currency.text.trim().toUpperCase();
    final country = _country.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      setState(() => _error = 'أدخل رمز عملة صحيحاً من ثلاثة أحرف مثل USD.');
      return;
    }
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      setState(() => _error = 'رمز الدولة يجب أن يتكون من حرفين مثل GB.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('$_purchaseApiUrl/api/v1/billing/subscription-plans')
          .replace(queryParameters: {
        'currencyCode': currency,
        if (country.isNotEmpty) 'countryCode': country,
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحميل الباقات.'
            : 'تعذر تحميل الباقات.');
      }
      if (!mounted) return;
      setState(() {
        _plans = (decoded['items'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _newIdempotencyKey() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  }

  String _displayName(Map<String, dynamic> plan) {
    final names = plan['displayName'];
    if (names is Map) {
      final localized = names['ar'] ?? names['en'];
      if (localized != null && localized.toString().trim().isNotEmpty) {
        return localized.toString();
      }
    }
    return plan['planKey']?.toString() ?? 'باقة اشتراك';
  }

  Future<void> _checkout(Map<String, dynamic> plan) async {
    final planId = plan['planId']?.toString();
    if (planId == null || planId.isEmpty) return;
    setState(() {
      _buyingPlan = planId;
      _error = null;
    });
    try {
      final token = await _purchaseStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول أولاً لشراء الاشتراك.');
      }
      if (_subscriptionSuccessUrl.isEmpty || _subscriptionCancelUrl.isEmpty) {
        throw Exception(
          'يجب ضبط رابطَي نجاح الدفع والإلغاء HTTPS عند بناء التطبيق.',
        );
      }
      final idempotency = _idempotencyKeys.putIfAbsent(
        planId,
        _newIdempotencyKey,
      );
      final response = await http.post(
        Uri.parse('$_purchaseApiUrl/api/v1/billing/subscriptions/checkout'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'planId': planId,
          'idempotencyKey': idempotency,
          'currencyCode': _currency.text.trim().toUpperCase(),
          'countryCode': _country.text.trim().isEmpty
              ? null
              : _country.text.trim().toUpperCase(),
          'successUrl': 'https://academiyat.example/subscription/success',
          'cancelUrl': 'https://academiyat.example/subscription/cancel',
        }),
      ).timeout(const Duration(seconds: 25));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'تعذر إنشاء جلسة الدفع.'
            : 'تعذر إنشاء جلسة الدفع.');
      }
      final checkoutUrl = Uri.tryParse(decoded['checkoutUrl']?.toString() ?? '');
      if (checkoutUrl == null || !checkoutUrl.isAbsolute
          || checkoutUrl.scheme != 'https') {
        throw Exception('أعاد مزود الدفع رابطاً غير صالح.');
      }
      final opened = await launchUrl(
        checkoutUrl,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw Exception('تعذر فتح صفحة الدفع على هذا الجهاز.');
      if (mounted) setState(() => _checkoutStarted = true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _buyingPlan = null);
    }
  }


  Future<void> _verifyActivation() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _purchaseStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول مجدداً للتحقق من الاشتراك.');
      }
      final response = await http.get(
        Uri.parse('$_purchaseApiUrl/api/v1/account/subscription'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        throw Exception('تعذر التحقق من حالة الاشتراك.');
      }
      if (decoded['hasSubscription'] == true && mounted) {
        Navigator.of(context).pop(true);
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لم يصل تأكيد الدفع بعد. أعد المحاولة بعد اكتمال إشعار مزود الدفع.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('اختيار باقة الأكاديمية')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('اختر العملة والسوق لعرض الأسعار المعتمدة من المنصة.'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _currency,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'العملة',
                    hintText: 'USD',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _country,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'الدولة (اختياري)',
                    hintText: 'GB',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _loading ? null : _loadPlans,
            icon: const Icon(Icons.search),
            label: const Text('عرض الباقات والأسعار'),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_checkoutStarted)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                onPressed: _loading ? null : _verifyActivation,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('تحقّق من تفعيل الاشتراك'),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!_loading && _error == null && _plans.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('لا توجد باقات مسعّرة لهذه العملة والسوق حالياً.'),
            ),
          for (final plan in _plans)
            Card(
              margin: const EdgeInsets.only(top: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayName(plan),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text('الخطة: ${plan['planKey'] ?? '—'}'),
                    Text('الفوترة: ${plan['billingInterval'] ?? '—'}'),
                    const SizedBox(height: 10),
                    Text(
                      '${plan['amountMinor']} ${plan['currencyCode']}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const Text('المبلغ معروض بالوحدة الصغرى للعملة.'),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _buyingPlan == null
                            ? () => _checkout(plan)
                            : null,
                        icon: _buyingPlan == plan['planId']
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.lock_outline),
                        label: const Text('المتابعة إلى الدفع'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          const Text(
            'الدفع في هذه النسخة تجريبي. لن يتم تفعيل الاشتراك إلا بعد التحقق من إشعار الدفع على الخادم.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    ),
  );
}
