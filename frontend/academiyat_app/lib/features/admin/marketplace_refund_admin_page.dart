import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class MarketplaceRefundAdminPage extends StatefulWidget {
  const MarketplaceRefundAdminPage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<MarketplaceRefundAdminPage> createState() => _MarketplaceRefundAdminPageState();
}

class _MarketplaceRefundAdminPageState extends State<MarketplaceRefundAdminPage> {
  final _storage = const FlutterSecureStorage();
  bool _loading = false;
  String? _message;
  List<Map<String, dynamic>> _payments = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    return {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
  }

  Future<void> _load() async {
    setState(() { _loading = true; _message = null; });
    try {
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/marketplace/payments'),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('تعذر تحميل المدفوعات (HTTP ${response.statusCode})');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final items = decoded['payments'] as List<dynamic>? ?? const [];
      if (!mounted) return;
      setState(() => _payments = items.map((e) => Map<String, dynamic>.from(e as Map)).toList());
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _amount(dynamic minor, dynamic currency) {
    final value = (minor as num? ?? 0).toInt();
    return '$value ${currency ?? ''} (minor units)';
  }

  Future<void> _refund(Map<String, dynamic> payment) async {
    final amount = TextEditingController(
      text: ((payment['grossAmountMinor'] as num).toInt() -
              (payment['refundedAmountMinor'] as num).toInt()).toString(),
    );
    final reference = TextEditingController();
    final reason = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تسجيل استرداد مالي'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('المتبقي: ${_amount(
                    (payment['grossAmountMinor'] as num).toInt() -
                    (payment['refundedAmountMinor'] as num).toInt(),
                    payment['currencyCode'],
                  )}'),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'مبلغ الاسترداد بأصغر وحدة للعملة',
                      helperText: 'القيمة بوحدات العملة الصغرى كما يعتمدها مزود الدفع.',
                    ),
                    validator: (v) {
                      final n = int.tryParse(v?.trim() ?? '');
                      return n == null || n <= 0 ? 'أدخل مبلغاً صحيحاً موجباً.' : null;
                    },
                  ),
                  TextFormField(
                    controller: reference,
                    maxLength: 40,
                    decoration: const InputDecoration(labelText: 'مرجع الاسترداد لدى مزود الدفع'),
                    validator: (v) => (v?.trim().length ?? 0) < 4 ? 'أدخل مرجعاً صحيحاً.' : null,
                  ),
                  TextFormField(
                    controller: reason,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'سبب الاسترداد'),
                    validator: (v) => (v?.trim().length ?? 0) < 5 ? 'اكتب سبباً واضحاً.' : null,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يجب تنفيذ الاسترداد فعلياً لدى مزود الدفع أولاً. هذه الشاشة تسجل العملية المحاسبية ولا تحول الأموال بنفسها.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(dialogContext, true);
              },
              child: const Text('تسجيل'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      amount.dispose(); reference.dispose(); reason.dispose();
      return;
    }
    setState(() { _loading = true; _message = null; });
    try {
      final paymentId = payment['paymentTransactionId'].toString();
      final idempotencyKey = 'refund-$paymentId-${amount.text.trim()}-${reference.text.trim()}';
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/marketplace/payments/$paymentId/refunds'),
        headers: await _headers(),
        body: jsonEncode({
          'amountMinor': int.parse(amount.text.trim()),
          'providerRefundReference': reference.text.trim(),
          'reason': reason.text.trim(),
          'idempotencyKey': idempotencyKey,
        }),
      ).timeout(const Duration(seconds: 25));
      if (response.statusCode != 201) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : 'تعذر تسجيل الاسترداد';
        throw Exception(code.toString());
      }
      await _load();
      if (mounted) setState(() => _message = 'تم تسجيل الاسترداد وتحديث أرصدة العمولة.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      amount.dispose(); reference.dispose(); reason.dispose();
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('المدفوعات والاستردادات'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading && _payments.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'سجل الاسترداد لا ينفذ التحويل البنكي أو الإلكتروني. نفّذ العملية لدى مزود الدفع ثم أدخل مرجعها هنا. الاستردادات المرتبطة بأرباح محجوزة أو مدفوعة تتطلب تسوية يدوية.',
                      ),
                    ),
                  ),
                  if (_message != null) Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_message!),
                  ),
                  if (_payments.isEmpty) const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('لا توجد معاملات دفع مسجلة.'),
                  ),
                  for (final payment in _payments)
                    Card(
                      child: ListTile(
                        title: Text('${payment['providerKey']} • ${payment['status']}'),
                        subtitle: Text(
                          '${payment['academyId'] ?? '—'} / ${payment['courseId'] ?? '—'}\n'
                          'الإجمالي: ${_amount(payment['grossAmountMinor'], payment['currencyCode'])}\n'
                          'المسترد: ${_amount(payment['refundedAmountMinor'], payment['currencyCode'])}',
                        ),
                        isThreeLine: true,
                        trailing: (payment['status'] == 'captured' || payment['status'] == 'partially_refunded')
                            ? IconButton(
                                tooltip: 'تسجيل استرداد',
                                onPressed: _loading ? null : () => _refund(payment),
                                icon: const Icon(Icons.currency_exchange),
                              )
                            : const Icon(Icons.lock_outline),
                      ),
                    ),
                ],
              ),
            ),
    ),
  );
}
