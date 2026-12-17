import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CreatorFinanceLoader = Future<Map<String, dynamic>> Function();

class CreatorFinancePage extends StatefulWidget {
  const CreatorFinancePage({super.key, this.loadFinance});

  final CreatorFinanceLoader? loadFinance;
  @override
  State<CreatorFinancePage> createState() => _CreatorFinancePageState();
}

class _CreatorFinancePageState extends State<CreatorFinancePage> {
  final _auth = AuthService();
  bool _busy = false;
  late Future<Map<String, dynamic>> _snapshot;

  @override
  void initState() { super.initState(); _snapshot = _load(); }

  Future<Map<String, dynamic>> _load() =>
      widget.loadFinance?.call() ?? _loadFromApi();

  Future<Map<String, dynamic>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/creator/finance'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
    if (response.statusCode == 404) throw Exception('أنشئ مساحة المنشئ أولاً.');
    if (response.statusCode != 200) throw Exception('تعذر تحميل السجل المالي (HTTP ' + response.statusCode.toString() + ').');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة السجل المالي غير صحيحة.');
    return Map<String, dynamic>.from(decoded);
  }

  String _money(dynamic minor, dynamic currency) {
    final amount = minor is num ? minor.toInt() : int.tryParse(minor?.toString() ?? '') ?? 0;
    return amount.toString() + ' ' + (currency?.toString() ?? '') + ' (وحدة صغرى)';
  }

  String? _normalizedCurrencyCode(dynamic value) {
    final currency = value?.toString().trim().toUpperCase() ?? '';
    return RegExp(r'^[A-Z]{3}

  Future<void> _requestPayout(Map<String, dynamic> data) async {
    final balances = (data['balances'] as List? ?? const []).whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['status'] == 'available')
        .toList();
    final currencies = balances
        .map((item) => _normalizedCurrencyCode(item['currencyCode']))
        .whereType<String>()
        .toSet()
        .toList()
      ..sort();
    if (currencies.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رصيد متاح للسحب حالياً.')),
      );
      return;
    }
    final amount = TextEditingController();
    final destination = TextEditingController();
    String currency = currencies.first;
    String provider = 'bank_transfer';
    String? error;
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
          title: const Text('طلب سحب الأرباح'),
          content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: currency,
                decoration: const InputDecoration(labelText: 'العملة', border: OutlineInputBorder()),
                items: currencies.map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
                onChanged: (value) => setDialogState(() => currency = value ?? currencies.first),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المبلغ بأصغر وحدة نقدية',
                  helperText: 'أدخل المبلغ كما يظهر بوحدة العملة الصغرى؛ سيتم التحقق من الرصيد المتاح في الخادم.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: provider,
                decoration: const InputDecoration(labelText: 'طريقة الاستلام', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'bank_transfer', child: Text('تحويل بنكي')),
                  DropdownMenuItem(value: 'paypal', child: Text('PayPal')),
                  DropdownMenuItem(value: 'wise', child: Text('Wise')),
                  DropdownMenuItem(value: 'local_wallet', child: Text('محفظة محلية')),
                  DropdownMenuItem(value: 'other', child: Text('طريقة أخرى')),
                ],
                onChanged: (value) => setDialogState(() => provider = value ?? 'bank_transfer'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: destination,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'مرجع وجهة الاستلام',
                  helperText: 'أدخل معرّفاً أو مرجعاً آمناً، ولا تضع كلمات مرور أو أرقام بطاقات كاملة.',
                  border: OutlineInputBorder(),
                ),
              ),
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              final amountMinor = int.tryParse(amount.text.trim());
              if (amountMinor == null || amountMinor <= 0 || destination.text.trim().length < 3) {
                setDialogState(() => error = 'أدخل مبلغاً موجباً ومرجع استلام صحيحاً.');
                return;
              }
              Navigator.pop(dialogContext, {
                'currencyCode': currency,
                'amountMinor': amountMinor,
                'payoutProvider': provider,
                'destinationReference': destination.text.trim(),
              });
            }, child: const Text('إرسال طلب السحب')),
          ],
        )),
      ),
    );
    amount.dispose();
    destination.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/payout-requests'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode(draft),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 201) {
        final decoded = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code == 'insufficient_available_balance'
            ? 'المبلغ المطلوب أكبر من الرصيد المتاح بعد احتساب طلبات السحب السابقة.'
            : code == 'active_creator_workspace_required'
                ? 'يجب أن تكون مساحة المنشئ معتمدة ونشطة لطلب السحب.'
                : code ?? 'تعذر إنشاء طلب السحب (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _snapshot = _load(); });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل طلب السحب وإرساله للمراجعة.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(String? value) => switch (value) {
    'pending' => 'قيد الانتظار',
    'available' => 'متاح',
    'held' => 'معلّق مؤقتاً',
    'reversed' => 'معكوس',
    'paid' => 'مدفوع',
    'requested' => 'طلب جديد',
    'under_review' => 'قيد المراجعة',
    'approved' => 'موافق عليه',
    'processing' => 'قيد المعالجة',
    'rejected' => 'مرفوض',
    'failed' => 'فشل',
    'cancelled' => 'ملغى',
    _ => value ?? '—',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الأرباح والعمولات والتسويات'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: () => setState(() => _snapshot = _load()), icon: const Icon(Icons.refresh)),
        ]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => setState(() => _snapshot = _load()), child: const Text('إعادة المحاولة')),
              ]),
            ));
            final data = snapshot.data!;
            final balances = (data['balances'] as List? ?? const []).whereType<Map>().toList();
            final commissions = (data['recentCommissions'] as List? ?? const []).whereType<Map>().toList();
            final payouts = (data['payoutRequests'] as List? ?? const []).whereType<Map>().toList();).hasMatch(currency) ? currency : null;
  }

  Future<void> _requestPayout(Map<String, dynamic> data) async {
    final balances = (data['balances'] as List? ?? const []).whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['status'] == 'available')
        .toList();
    final currencies = balances.map((item) => item['currencyCode']?.toString() ?? '')
        .where((value) => value.isNotEmpty).toSet().toList();
    if (currencies.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رصيد متاح للسحب حالياً.')),
      );
      return;
    }
    final amount = TextEditingController();
    final destination = TextEditingController();
    String currency = currencies.first;
    String provider = 'bank_transfer';
    String? error;
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
          title: const Text('طلب سحب الأرباح'),
          content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: currency,
                decoration: const InputDecoration(labelText: 'العملة', border: OutlineInputBorder()),
                items: currencies.map((value) => DropdownMenuItem(value: value, child: Text(value))).toList(),
                onChanged: (value) => setDialogState(() => currency = value ?? currencies.first),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المبلغ بأصغر وحدة نقدية',
                  helperText: 'أدخل المبلغ كما يظهر بوحدة العملة الصغرى؛ سيتم التحقق من الرصيد المتاح في الخادم.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: provider,
                decoration: const InputDecoration(labelText: 'طريقة الاستلام', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'bank_transfer', child: Text('تحويل بنكي')),
                  DropdownMenuItem(value: 'paypal', child: Text('PayPal')),
                  DropdownMenuItem(value: 'wise', child: Text('Wise')),
                  DropdownMenuItem(value: 'local_wallet', child: Text('محفظة محلية')),
                  DropdownMenuItem(value: 'other', child: Text('طريقة أخرى')),
                ],
                onChanged: (value) => setDialogState(() => provider = value ?? 'bank_transfer'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: destination,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'مرجع وجهة الاستلام',
                  helperText: 'أدخل معرّفاً أو مرجعاً آمناً، ولا تضع كلمات مرور أو أرقام بطاقات كاملة.',
                  border: OutlineInputBorder(),
                ),
              ),
              if (error != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              final amountMinor = int.tryParse(amount.text.trim());
              if (amountMinor == null || amountMinor <= 0 || destination.text.trim().length < 3) {
                setDialogState(() => error = 'أدخل مبلغاً موجباً ومرجع استلام صحيحاً.');
                return;
              }
              Navigator.pop(dialogContext, {
                'currencyCode': currency,
                'amountMinor': amountMinor,
                'payoutProvider': provider,
                'destinationReference': destination.text.trim(),
              });
            }, child: const Text('إرسال طلب السحب')),
          ],
        )),
      ),
    );
    amount.dispose();
    destination.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/payout-requests'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode(draft),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 201) {
        final decoded = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code == 'insufficient_available_balance'
            ? 'المبلغ المطلوب أكبر من الرصيد المتاح بعد احتساب طلبات السحب السابقة.'
            : code == 'active_creator_workspace_required'
                ? 'يجب أن تكون مساحة المنشئ معتمدة ونشطة لطلب السحب.'
                : code ?? 'تعذر إنشاء طلب السحب (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _snapshot = _load(); });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل طلب السحب وإرساله للمراجعة.')),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(String? value) => switch (value) {
    'pending' => 'قيد الانتظار',
    'available' => 'متاح',
    'held' => 'معلّق مؤقتاً',
    'reversed' => 'معكوس',
    'paid' => 'مدفوع',
    'requested' => 'طلب جديد',
    'under_review' => 'قيد المراجعة',
    'approved' => 'موافق عليه',
    'processing' => 'قيد المعالجة',
    'rejected' => 'مرفوض',
    'failed' => 'فشل',
    'cancelled' => 'ملغى',
    _ => value ?? '—',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الأرباح والعمولات والتسويات'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: () => setState(() => _snapshot = _load()), icon: const Icon(Icons.refresh)),
        ]),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => setState(() => _snapshot = _load()), child: const Text('إعادة المحاولة')),
              ]),
            ));
            final data = snapshot.data!;
            final balances = (data['balances'] as List? ?? const []).whereType<Map>().toList();
            final commissions = (data['recentCommissions'] as List? ?? const []).whereType<Map>().toList();
            final payouts = (data['payoutRequests'] as List? ?? const []).whereType<Map>().toList();
            final hasWithdrawableBalance = balances.any((item) =>
                item['status'] == 'available' &&
                _normalizedCurrencyCode(item['currencyCode']) != null);
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('ملخص العمولات حسب العملة والحالة', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              if (balances.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد قيود عمولات مسجلة حتى الآن. تظهر العمليات هنا بعد تسجيل معاملات السوق وتسوية عمولاتها.'))),
              for (final row in balances)
                Card(child: ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: Text(_status(row['status']?.toString()) + ' • ' + (row['currencyCode'] ?? '').toString()),
                  subtitle: Text('عدد القيود: ' + (row['entryCount'] ?? 0).toString() +
                      '\nإجمالي المبيعات: ' + _money(row['grossAmountMinor'], row['currencyCode']) +
                      '\nحصة المنصة: ' + _money(row['platformAmountMinor'], row['currencyCode'])),
                  isThreeLine: true,
                  trailing: Text(_money(row['creatorAmountMinor'], row['currencyCode']), style: Theme.of(context).textTheme.titleSmall),
                )),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: _busy || !hasWithdrawableBalance
                      ? null
                      : () => _requestPayout(data),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('طلب سحب الأرباح'),
                ),
              ),
              if (!hasWithdrawableBalance)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('لا يوجد رصيد متاح للسحب حالياً. يظهر طلب السحب عند توفر رصيد متاح بعملة صالحة.'),
                ),
              const Divider(height: 32),
              Text('آخر قيود العمولات', style: Theme.of(context).textTheme.titleLarge),
              if (commissions.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد قيود عمولات.')),
              for (final item in commissions)
                Card(child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(_money(item['creatorAmountMinor'], item['currencyCode']) + ' • ' + _status(item['status']?.toString())),
                  subtitle: Text('إجمالي العملية: ' + _money(item['grossAmountMinor'], item['currencyCode']) +
                      '\nعمولة المنصة: ' + _money(item['platformAmountMinor'], item['currencyCode']) +
                      '\nالتاريخ: ' + (item['createdAt'] ?? '').toString()),
                  isThreeLine: true,
                )),
              const Divider(height: 32),
              Text('طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
              if (payouts.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('لا توجد طلبات سحب مسجلة.')),
              for (final item in payouts)
                Card(child: ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: Text(_money(item['amountMinor'], item['currencyCode']) + ' • ' + _status(item['status']?.toString())),
                  subtitle: Text((item['payoutProvider'] ?? '').toString() + ' • ' + (item['destinationReference'] ?? '').toString() +
                      '\n' + (item['createdAt'] ?? '').toString()),
                )),
              const SizedBox(height: 16),
              const Text('هذه الشاشة تعرض السجل المالي المسجل فقط. طلب السحب، اعتماد التسوية، وربط مزودي الدفع يحتاج إلى تفعيل عملياتها الإدارية ومزوديها قبل إتاحتها.'),
            ]);
          },
        ),
      ),
    );
  }
}
