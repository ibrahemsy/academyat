import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class CreatorFinancePage extends StatefulWidget {
  const CreatorFinancePage({super.key});
  @override
  State<CreatorFinancePage> createState() => _CreatorFinancePageState();
}

class _CreatorFinancePageState extends State<CreatorFinancePage> {
  final _auth = AuthService();
  late Future<Map<String, dynamic>> _snapshot;

  @override
  void initState() { super.initState(); _snapshot = _load(); }

  Future<Map<String, dynamic>> _load() async {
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
