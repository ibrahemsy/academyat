import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../core/learning_helpers.dart';

class CreatorEarningsPage extends StatefulWidget {
  const CreatorEarningsPage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<CreatorEarningsPage> createState() => _CreatorEarningsPageState();
}

class _CreatorEarningsPageState extends State<CreatorEarningsPage> {
  static const _storage = FlutterSecureStorage();
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  List<Map<String, dynamic>> _currencies = [];
  List<Map<String, dynamic>> _requests = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('يرجى تسجيل الدخول مجدداً.');
    }
    return token;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/earnings'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل الأرباح (HTTP ${response.statusCode})');
      }
      final historyResponse = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/payout-requests'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final historyDecoded = jsonDecode(utf8.decode(historyResponse.bodyBytes));
      if (historyResponse.statusCode != 200) {
        throw Exception('تعذر تحميل سجل طلبات السحب (HTTP ${historyResponse.statusCode})');
      }
      final rows = decoded is Map ? decoded['currencies'] as List? ?? const [] : const [];
      final historyRows = historyDecoded is Map ? historyDecoded['requests'] as List? ?? const [] : const [];
      if (!mounted) return;
      setState(() {
        _currencies = rows.whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row)).toList();
        _requests = historyRows.whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row)).toList();
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _currencyExponent(String code) {
    const zero = {'BIF', 'CLP', 'DJF', 'GNF', 'ISK', 'JPY', 'KMF', 'KRW', 'PYG', 'RWF', 'UGX', 'UYI', 'VND', 'VUV', 'XAF', 'XOF', 'XPF'};
    const three = {'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'};
    const four = {'CLF', 'UYW'};
    if (zero.contains(code)) return 0;
    if (three.contains(code)) return 3;
    if (four.contains(code)) return 4;
    return 2;
  }

  int? _parseMajorAmount(String input, String currency) {
    final rawValue = input.trim();
    if (!RegExp(r'^(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d+)?$').hasMatch(rawValue)) return null;
    final value = rawValue.replaceAll(',', '');
    final exponent = _currencyExponent(currency);
    final parts = value.split('.');
    final fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > exponent) return null;
    final padded = fraction.padRight(exponent, '0');
    final whole = int.tryParse(parts[0]);
    final minorFraction = exponent == 0 || padded.isEmpty ? 0 : int.tryParse(padded);
    if (whole == null || minorFraction == null) return null;
    return whole * _pow10(exponent) + minorFraction;
  }

  int _pow10(int exponent) {
    var value = 1;
    for (var i = 0; i < exponent; i++) {
      value *= 10;
    }
    return value;
  }

  Future<void> _requestPayout() async {
    if (_currencies.isEmpty) return;
    final amount = TextEditingController();
    final destination = TextEditingController();
    var currency = _currencies.first['currencyCode']?.toString() ?? 'USD';
    var provider = 'bank_transfer';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('طلب سحب المستحقات'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: currency,
                    decoration: const InputDecoration(labelText: 'العملة'),
                    items: _currencies.map((row) {
                      final code = row['currencyCode'].toString();
                      return DropdownMenuItem(value: code, child: Text(code));
                    }).toList(),
                    onChanged: (value) => setDialogState(() => currency = value ?? currency),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'المبلغ المطلوب (بالوحدة الرئيسية)'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: provider,
                    decoration: const InputDecoration(labelText: 'طريقة الاستلام'),
                    items: const [
                      DropdownMenuItem(value: 'bank_transfer', child: Text('تحويل بنكي')),
                      DropdownMenuItem(value: 'sham_cash', child: Text('شام كاش')),
                      DropdownMenuItem(value: 'paypal', child: Text('PayPal')),
                      DropdownMenuItem(value: 'wise', child: Text('Wise')),
                      DropdownMenuItem(value: 'other', child: Text('طريقة أخرى')),
                    ],
                    onChanged: (value) => setDialogState(() => provider = value ?? provider),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: destination,
                    maxLength: 200,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'بيانات الاستلام / مرجع الوجهة',
                      helperText: 'أدخل مرجع الاستلام فقط، ولا تضع كلمات مرور أو رموز تحقق.',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إرسال الطلب')),
            ],
          ),
        ),
      ),
    );
    if (accepted != true) {
      amount.dispose();
      destination.dispose();
      return;
    }

    final amountMinor = _parseMajorAmount(amount.text, currency);
    final destinationValue = destination.text.trim();
    amount.dispose();
    destination.dispose();
    if (amountMinor == null || amountMinor <= 0 || destinationValue.length < 4) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تحقق من المبلغ وبيانات الاستلام.')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/payout-requests'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'currencyCode': currency,
          'amountMinor': amountMinor,
          'payoutProvider': provider,
          'destinationReference': destinationValue,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء طلب السحب (HTTP ${response.statusCode})');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال طلب السحب للمراجعة. لم يتم تحويل الأموال بعد.')),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _payoutStatusLabel(String status) => switch (status) {
    'requested' => 'بانتظار المراجعة',
    'under_review' => 'قيد المراجعة',
    'approved' => 'تم الاعتماد',
    'processing' => 'قيد التحويل',
    'paid' => 'تم الدفع',
    'rejected' => 'مرفوض',
    'failed' => 'فشل التحويل',
    'cancelled' => 'ملغى',
    _ => status,
  };

  Widget _metric(String title, int amount, String currency, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(title)),
            Text(formatMinorCurrency(amount, currency),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('أرباح المبدع ومستحقاته'),
            actions: [
              IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
              const SizedBox(width: 8),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Card(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          child: const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'تُتاح الأرباح بعد فترة تسوية 14 يوماً. إرسال طلب السحب لا يعني تنفيذ التحويل؛ يجب أن تراجعه الإدارة وتؤكد عملية الدفع.',
                            ),
                          ),
                        ),
                        if (_currencies.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text('لا توجد مستحقات مسجلة لهذا الحساب حتى الآن.'),
                            ),
                          ),
                        for (final row in _currencies) ...[
                          const SizedBox(height: 12),
                          Text(row['currencyCode']?.toString() ?? '',
                              style: Theme.of(context).textTheme.titleLarge),
                          _metric('إجمالي المبيعات', (row['grossMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.shopping_bag_outlined),
                          _metric('عمولة المنصة', (row['platformCommissionMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.account_balance_outlined),
                          _metric('صافي مستحقاتك', (row['creatorNetMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.payments_outlined),
                          _metric('قيد التسوية', (row['pendingMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.hourglass_top),
                          _metric('متاح للسحب', (row['availableMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.account_balance_wallet_outlined),
                          _metric('محتجز', (row['heldMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.lock_outline),
                          _metric('تم دفعه', (row['paidMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.check_circle_outline),
                        ],
                        const SizedBox(height: 24),
                        Text('سجل طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
                        if (_requests.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('لم ترسل طلبات سحب حتى الآن.'),
                          ),
                        for (final request in _requests)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.receipt_long_outlined),
                              title: Text(formatMinorCurrency(
                                (request['amountMinor'] as num?)?.toInt() ?? 0,
                                request['currencyCode']?.toString() ?? 'USD',
                              )),
                              subtitle: Text(
                                '${request['payoutProvider']} • ${_payoutStatusLabel(request['status']?.toString() ?? '')}',
                              ),
                              trailing: Text(
                                request['createdAt']?.toString().split('T').first ?? '',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _submitting || _currencies.isEmpty ? null : _requestPayout,
                          icon: _submitting
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.payments_outlined),
                          label: const Text('طلب سحب المستحقات'),
                        ),
                      ],
                    ),
        ),
      );
}
).hasMatch(value)) return null;
    final exponent = _currencyExponent(currency);
    final parts = value.split('.');
    final fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > exponent) return null;
    final padded = fraction.padRight(exponent, '0');
    final whole = int.tryParse(parts[0]);
    final minorFraction = exponent == 0 || padded.isEmpty ? 0 : int.tryParse(padded);
    if (whole == null || minorFraction == null) return null;
    return whole * _pow10(exponent) + minorFraction;
  }

  int _pow10(int exponent) {
    var value = 1;
    for (var i = 0; i < exponent; i++) {
      value *= 10;
    }
    return value;
  }

  Future<void> _requestPayout() async {
    if (_currencies.isEmpty) return;
    final amount = TextEditingController();
    final destination = TextEditingController();
    var currency = _currencies.first['currencyCode']?.toString() ?? 'USD';
    var provider = 'bank_transfer';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('طلب سحب المستحقات'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: currency,
                    decoration: const InputDecoration(labelText: 'العملة'),
                    items: _currencies.map((row) {
                      final code = row['currencyCode'].toString();
                      return DropdownMenuItem(value: code, child: Text(code));
                    }).toList(),
                    onChanged: (value) => setDialogState(() => currency = value ?? currency),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'المبلغ المطلوب (بالوحدة الرئيسية)'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: provider,
                    decoration: const InputDecoration(labelText: 'طريقة الاستلام'),
                    items: const [
                      DropdownMenuItem(value: 'bank_transfer', child: Text('تحويل بنكي')),
                      DropdownMenuItem(value: 'sham_cash', child: Text('شام كاش')),
                      DropdownMenuItem(value: 'paypal', child: Text('PayPal')),
                      DropdownMenuItem(value: 'wise', child: Text('Wise')),
                      DropdownMenuItem(value: 'other', child: Text('طريقة أخرى')),
                    ],
                    onChanged: (value) => setDialogState(() => provider = value ?? provider),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: destination,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'بيانات الاستلام / مرجع الوجهة',
                      helperText: 'أدخل مرجع الاستلام فقط، ولا تضع كلمات مرور أو رموز تحقق.',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إرسال الطلب')),
            ],
          ),
        ),
      ),
    );
    if (accepted != true) {
      amount.dispose();
      destination.dispose();
      return;
    }

    final amountMinor = _parseMajorAmount(amount.text, currency);
    final destinationValue = destination.text.trim();
    amount.dispose();
    destination.dispose();
    if (amountMinor == null || amountMinor <= 0 || destinationValue.length < 4) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تحقق من المبلغ وبيانات الاستلام.')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/payout-requests'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'currencyCode': currency,
          'amountMinor': amountMinor,
          'payoutProvider': provider,
          'destinationReference': destinationValue,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء طلب السحب (HTTP ${response.statusCode})');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إرسال طلب السحب للمراجعة. لم يتم تحويل الأموال بعد.')),
        );
      }
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _payoutStatusLabel(String status) => switch (status) {
    'requested' => 'بانتظار المراجعة',
    'under_review' => 'قيد المراجعة',
    'approved' => 'تم الاعتماد',
    'processing' => 'قيد التحويل',
    'paid' => 'تم الدفع',
    'rejected' => 'مرفوض',
    'failed' => 'فشل التحويل',
    'cancelled' => 'ملغى',
    _ => status,
  };

  Widget _metric(String title, int amount, String currency, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(title)),
            Text(formatMinorCurrency(amount, currency),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('أرباح المبدع ومستحقاته'),
            actions: [
              IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh)),
              const SizedBox(width: 8),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Card(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          child: const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'تُتاح الأرباح بعد فترة تسوية 14 يوماً. إرسال طلب السحب لا يعني تنفيذ التحويل؛ يجب أن تراجعه الإدارة وتؤكد عملية الدفع.',
                            ),
                          ),
                        ),
                        if (_currencies.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text('لا توجد مستحقات مسجلة لهذا الحساب حتى الآن.'),
                            ),
                          ),
                        for (final row in _currencies) ...[
                          const SizedBox(height: 12),
                          Text(row['currencyCode']?.toString() ?? '',
                              style: Theme.of(context).textTheme.titleLarge),
                          _metric('إجمالي المبيعات', (row['grossMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.shopping_bag_outlined),
                          _metric('عمولة المنصة', (row['platformCommissionMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.account_balance_outlined),
                          _metric('صافي مستحقاتك', (row['creatorNetMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.payments_outlined),
                          _metric('قيد التسوية', (row['pendingMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.hourglass_top),
                          _metric('متاح للسحب', (row['availableMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.account_balance_wallet_outlined),
                          _metric('محتجز', (row['heldMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.lock_outline),
                          _metric('تم دفعه', (row['paidMinor'] as num?)?.toInt() ?? 0, row['currencyCode'].toString(), Icons.check_circle_outline),
                        ],
                        const SizedBox(height: 24),
                        Text('سجل طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
                        if (_requests.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('لم ترسل طلبات سحب حتى الآن.'),
                          ),
                        for (final request in _requests)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.receipt_long_outlined),
                              title: Text(formatMinorCurrency(
                                (request['amountMinor'] as num?)?.toInt() ?? 0,
                                request['currencyCode']?.toString() ?? 'USD',
                              )),
                              subtitle: Text(
                                '${request['payoutProvider']} • ${_payoutStatusLabel(request['status']?.toString() ?? '')}',
                              ),
                              trailing: Text(
                                request['createdAt']?.toString().split('T').first ?? '',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _submitting || _currencies.isEmpty ? null : _requestPayout,
                          icon: _submitting
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.payments_outlined),
                          label: const Text('طلب سحب المستحقات'),
                        ),
                      ],
                    ),
        ),
      );
}
