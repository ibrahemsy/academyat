import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class SubscriptionPlansPage extends StatefulWidget {
  const SubscriptionPlansPage({this.loadPlans, this.submitAction, this.loadAccessToken, super.key});

  /// Optional sources keep previews and widget tests independent of a live API.
  final Future<List<Map<String, dynamic>>> Function()? loadPlans;
  final Future<void> Function(String path, Map<String, dynamic> body)? submitAction;
  final Future<String?> Function()? loadAccessToken;
  @override
  State<SubscriptionPlansPage> createState() => _SubscriptionPlansPageState();
}

class _SubscriptionPlansPageState extends State<SubscriptionPlansPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _plans;
  bool _busy = false;
  String? _message;

  @override
  void initState() { super.initState(); _plans = _load(); }

  Future<List<Map<String, dynamic>>> _load() =>
      widget.loadPlans?.call() ?? _loadFromApi();

  Future<String> _token() async {
    final token = await (widget.loadAccessToken?.call() ?? _auth.ensureAccessToken());
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول بصلاحية المدير العام.');
    return token;
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _token();
    if (!mounted) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/subscription-plans'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
    if (response.statusCode != 200) throw Exception('تعذر تحميل خطط الاشتراك (HTTP ' + response.statusCode.toString() + ').');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة خطط الاشتراك غير صحيحة.');
    return decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _disposeDialogControllers(
    Iterable<TextEditingController> controllers,
  ) async {
    // showDialog completes when pop is requested, while the reverse transition
    // can still paint its TextFields. Dispose only after that transition ends.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    for (final controller in controllers) {
      controller.dispose();
    }
  }

  Future<void> _createPlan() async {
    final key = TextEditingController();
    final ar = TextEditingController();
    final en = TextEditingController();
    final country = TextEditingController();
    final currency = TextEditingController(text: 'USD');
    final amount = TextEditingController(text: '0');
    final product = TextEditingController();
    String interval = 'monthly';
    String provider = 'web';
    String? error;
    final draft = await showDialog<Map<String, dynamic>>(context: context, builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('إنشاء خطة اشتراك'),
        content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: key, decoration: const InputDecoration(labelText: 'معرّف الخطة (plan key)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: ar, decoration: const InputDecoration(labelText: 'اسم الخطة بالعربية', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: en, decoration: const InputDecoration(labelText: 'اسم الخطة بالإنجليزية', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(value: interval, decoration: const InputDecoration(labelText: 'دورة الفوترة', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'monthly', child: Text('شهري')),
              DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
              DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
            ], onChanged: (v) => setDialogState(() => interval = v ?? 'monthly')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(value: provider, decoration: const InputDecoration(labelText: 'قناة التسعير', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'web', child: Text('الويب')),
              DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
              DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
              DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
            ], onChanged: (v) => setDialogState(() => provider = v ?? 'web')),
          const SizedBox(height: 8),
          TextField(controller: country, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'رمز الدولة (اختياري، حرفان)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: currency, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'رمز العملة (3 أحرف)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بأصغر وحدة نقدية', helperText: 'لا تفترض أن جميع العملات تستخدم منزلتين عشريتين.', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: product, decoration: const InputDecoration(labelText: 'معرّف المنتج لدى المتجر (اختياري)', border: OutlineInputBorder())),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final planKey = key.text.trim().toLowerCase();
            final countryCode = country.text.trim().toUpperCase();
            final currencyCode = currency.text.trim().toUpperCase();
            final amountMinor = int.tryParse(amount.text.trim());
            if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(planKey) || ar.text.trim().isEmpty || en.text.trim().isEmpty) {
              setDialogState(() => error = 'أدخل معرّفاً صالحاً واسم الخطة باللغتين.');
              return;
            }
            if (!RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode) ||
                (countryCode.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(countryCode)) ||
                amountMinor == null || amountMinor < 0) {
              setDialogState(() => error = 'تحقق من الدولة والعملة والسعر.');
              return;
            }
            Navigator.pop(dialogContext, {
              'planKey': planKey,
              'displayName': {'ar': ar.text.trim(), 'en': en.text.trim()},
              'billingInterval': interval,
              'currencyCode': currencyCode,
              'provider': provider,
              'countryCode': countryCode.isEmpty ? null : countryCode,
              'providerProductId': product.text.trim().isEmpty ? null : product.text.trim(),
              'amountMinor': amountMinor,
            });
          }, child: const Text('إنشاء الخطة')),
        ],
      ))),
    );
    await _disposeDialogControllers([key, ar, en, country, currency, amount, product]);
    if (draft == null || !mounted) return;
    await _send('/api/v1/admin/subscription-plans', draft, 'تم إنشاء خطة الاشتراك.');
  }

  Future<void> _addPrice(Map<String, dynamic> plan) async {
    final country = TextEditingController();
    final currency = TextEditingController(text: 'USD');
    final amount = TextEditingController();
    final product = TextEditingController();
    final reason = TextEditingController();
    String provider = 'web';
    String? error;
    final draft = await showDialog<Map<String, dynamic>>(context: context, builder: (dialogContext) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('إضافة سعر جديد للخطة'),
        content: SizedBox(width: 500, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(value: provider, decoration: const InputDecoration(labelText: 'قناة التسعير', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'web', child: Text('الويب')),
              DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
              DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
              DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
            ], onChanged: (v) => setDialogState(() => provider = v ?? 'web')),
          const SizedBox(height: 8),
          TextField(controller: country, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'رمز الدولة (اختياري)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: currency, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'رمز العملة', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بأصغر وحدة نقدية', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: product, decoration: const InputDecoration(labelText: 'معرّف المنتج (اختياري)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: reason, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'سبب تغيير السعر', border: OutlineInputBorder())),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final countryCode = country.text.trim().toUpperCase();
            final currencyCode = currency.text.trim().toUpperCase();
            final amountMinor = int.tryParse(amount.text.trim());
            if (!RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode) ||
                (countryCode.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(countryCode)) ||
                amountMinor == null || amountMinor < 0 || reason.text.trim().isEmpty) {
              setDialogState(() => error = 'أدخل رمز عملة صحيحاً ورمز دولة صحيحاً إن وجد وسعراً وسبب التغيير.');
              return;
            }
            Navigator.pop(dialogContext, {
              'currencyCode': currencyCode,
              'provider': provider,
              'countryCode': countryCode.isEmpty ? null : countryCode,
              'providerProductId': product.text.trim().isEmpty ? null : product.text.trim(),
              'amountMinor': amountMinor,
              'reason': reason.text.trim(),
            });
          }, child: const Text('حفظ السعر')),
        ],
      ))),
    );
    await _disposeDialogControllers([country, currency, amount, product, reason]);
    if (draft == null || !mounted) return;
    final id = plan['id']?.toString() ?? '';
    if (id.isEmpty) return;
    await _send('/api/v1/admin/subscription-plans/' + Uri.encodeComponent(id) + '/prices', draft, 'تم إضافة السعر الجديد.');
  }

  Future<void> _send(String path, Map<String, dynamic> body, String success) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (widget.submitAction != null) {
        await widget.submitAction!(path, body);
        if (!mounted) return;
        setState(() { _message = success; _plans = _load(); });
        return;
      }
      final token = await _token();
      if (!mounted) return;
      final response = await http.post(Uri.parse('$apiBaseUrl' + path),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode(body)).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final decoded = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code ?? 'تعذر حفظ البيانات (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = success; _plans = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('خطط الاشتراك والأسعار'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () {
            setState(() {
              _plans = _load();
            });
          }, icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createPlan, icon: const Icon(Icons.add), label: const Text('خطة جديدة')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _plans,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: () {
            setState(() {
              _plans = _load();
            });
          }, child: const Text('إعادة المحاولة')),
            ])));
            final rows = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              if (_message != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_message!)),
              const Text('تُدار هنا الخطط وأسعارها حسب البلد والعملة وقناة الشراء. إنشاء خطة لا يعني أن اشتراك المستخدم أو تحصيل الدفع قد فُعّل تلقائياً.'),
              const SizedBox(height: 12),
              if (rows.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد خطط اشتراك بعد.')),
              for (final row in rows)
                Builder(builder: (context) {
                  final plan = row['plan'] is Map ? Map<String, dynamic>.from(row['plan']) : <String, dynamic>{};
                  final name = plan['displayName'] is Map
                      ? (plan['displayName']['ar'] ?? plan['displayName']['en'] ?? plan['planKey'])
                      : plan['planKey'];
                  final prices = (row['prices'] as List? ?? const []).whereType<Map>().toList();
                  return Card(child: ExpansionTile(
                    leading: const Icon(Icons.workspace_premium_outlined),
                    title: Text(name?.toString() ?? 'خطة'),
                    subtitle: Text((plan['planKey'] ?? '').toString() + ' • ' + (plan['billingInterval'] ?? '').toString()),
                    children: [
                      for (final price in prices)
                        ListTile(
                          title: Text((price['amountMinor'] ?? 0).toString() + ' ' + (price['currencyCode'] ?? '').toString()),
                          subtitle: Text((price['provider'] ?? '').toString() + ' • ' + (price['countryCode'] ?? 'كل الدول').toString() +
                              ' • ' + (price['effectiveUntil'] ?? 'ساري').toString()),
                        ),
                      Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                        onPressed: _busy ? null : () => _addPrice(plan),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة سعر / تحديث السعر'),
                      )),
                    ],
                  ));
                }),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
