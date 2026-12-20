import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef InstitutionFinanceLoader = Future<Map<String, dynamic>> Function({
  required int page,
  String? currencyCode,
  DateTime? fromUtc,
  DateTime? toUtc,
});
typedef InstitutionFinanceEntryCreator = Future<void> Function(
  Map<String, dynamic> request,
);
typedef InstitutionRefundRecorder = Future<void> Function(
  String orderId,
  Map<String, dynamic> request,
);
typedef InstitutionFinanceEntryReverser = Future<void> Function(
  String entryId,
  Map<String, dynamic> request,
);
typedef InstitutionFinanceExporter = Future<void> Function();

class InstitutionFinancePage extends StatefulWidget {
  const InstitutionFinancePage({
    required this.institutionId,
    required this.institutionName,
    required this.role,
    this.loadLedger,
    this.createEntry,
    this.recordRefund,
    this.reverseEntry,
    this.exportStatement,
    this.httpClient,
    this.loadAccessToken,
    super.key,
  });

  final String institutionId;
  final String institutionName;
  final String role;
  final InstitutionFinanceLoader? loadLedger;
  final InstitutionFinanceEntryCreator? createEntry;
  final InstitutionRefundRecorder? recordRefund;
  final InstitutionFinanceEntryReverser? reverseEntry;
  final InstitutionFinanceExporter? exportStatement;
  final http.Client? httpClient;
  final Future<String?> Function()? loadAccessToken;

  @override
  State<InstitutionFinancePage> createState() => _InstitutionFinancePageState();
}

class _InstitutionFinancePageState extends State<InstitutionFinancePage> {
  final _auth = AuthService();
  late Future<Map<String, dynamic>> _ledger;
  int _page = 1;
  String? _currency;
  DateTime? _fromDate;
  DateTime? _toDate;
  bool _busy = false;

  bool get _canAccess =>
      widget.role == 'institution_owner' ||
      widget.role == 'institution_admin' ||
      widget.role == 'institution_finance';

  DateTime? get _fromUtc => _fromDate == null
      ? null
      : DateTime(_fromDate!.year, _fromDate!.month, _fromDate!.day).toUtc();

  DateTime? get _toUtcExclusive => _toDate == null
      ? null
      : DateTime(_toDate!.year, _toDate!.month, _toDate!.day + 1).toUtc();

  @override
  void initState() {
    super.initState();
    _ledger = _canAccess ? _load() : Future.value(<String, dynamic>{});
  }

  Future<String> _token() async {
    final token = widget.loadAccessToken != null
        ? await widget.loadAccessToken!.call()
        : await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً.');
    }
    return token;
  }

  Future<http.Response> _request(
    Future<http.Response> Function(http.Client client) action,
  ) async {
    final client = widget.httpClient ?? http.Client();
    try {
      return await action(client).timeout(const Duration(seconds: 20));
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  Future<Map<String, dynamic>> _load() async {
    if (widget.loadLedger != null) {
      return widget.loadLedger!(
        page: _page,
        currencyCode: _currency,
        fromUtc: _fromUtc,
        toUtc: _toUtcExclusive,
      );
    }
    final token = await _token();
    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/institutions/${widget.institutionId}/finance/ledger',
    ).replace(queryParameters: {
      'page': '$_page',
      'pageSize': '25',
      if (_currency != null) 'currencyCode': _currency!,
      if (_fromUtc != null) 'fromUtc': _fromUtc!.toIso8601String(),
      if (_toUtcExclusive != null) 'toUtc': _toUtcExclusive!.toIso8601String(),
    });
    final response = await _request((client) => client.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('لا تملك صلاحية الوصول إلى مالية المؤسسة.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل السجل المالي (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة السجل المالي غير صحيحة.');
    return Map<String, dynamic>.from(decoded);
  }

  Future<void> _exportStatement() async {
    if (widget.exportStatement != null) {
      await widget.exportStatement!();
      return;
    }
    final token = await _token();
    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/institutions/${widget.institutionId}/finance/ledger/export',
    ).replace(queryParameters: {
      if (_currency != null) 'currencyCode': _currency!,
      if (_fromUtc != null) 'fromUtc': _fromUtc!.toIso8601String(),
      if (_toUtcExclusive != null) 'toUtc': _toUtcExclusive!.toIso8601String(),
    });
    final response = await _request((client) => client.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('لا تملك صلاحية تصدير مالية المؤسسة.');
    if (response.statusCode == 413) throw Exception('التقرير يتجاوز حد 10,000 قيد؛ استخدم فلاتر التاريخ أو العملة.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تصدير السجل المالي (HTTP ${response.statusCode}).');
    }
    final savedPath = await FilePicker.platform.saveFile(
      dialogTitle: 'حفظ كشف مالية المؤسسة',
      fileName: 'institution-finance-${widget.institutionId}.csv',
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      bytes: response.bodyBytes,
    );
    if (savedPath == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم حفظ كشف المالية: $savedPath')),
    );
  }

  Future<void> _createEntry(Map<String, dynamic> request) async {
    if (widget.createEntry != null) return widget.createEntry!(request);
    final token = await _token();
    final response = await _request((client) => client.post(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/finance/entries'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(request),
    ));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر تسجيل القيد المالي (HTTP ${response.statusCode}).');
    }
  }

  Future<void> _reverseEntryRequest(String entryId, Map<String, dynamic> request) async {
    if (widget.reverseEntry != null) return widget.reverseEntry!(entryId, request);
    final token = await _token();
    final response = await _request((client) => client.post(
      Uri.parse(
        '$apiBaseUrl/api/v1/institutions/${widget.institutionId}/finance/entries/${Uri.encodeComponent(entryId)}/reverse',
      ),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(request),
    ));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر عكس القيد (HTTP ${response.statusCode}).');
    }
  }

  Future<void> _reverseEntry(Map<String, dynamic> entry) async {
    final entryId = entry['id']?.toString() ?? '';
    if (entryId.isEmpty) return;
    final description = TextEditingController(
      text: 'عكس القيد: ${entry['description'] ?? ''}',
    );
    final reference = TextEditingController();
    final route = DialogRoute<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('عكس القيد المالي'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('سيُضاف قيد مقابل دون تعديل السجل الأصلي.'),
              TextField(
                controller: description,
                maxLength: 500,
                decoration: const InputDecoration(labelText: 'سبب العكس'),
              ),
              TextField(
                controller: reference,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'مرجع خارجي (اختياري)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (description.text.trim().length < 2) return;
              Navigator.pop(dialogContext, {
                'description': description.text.trim(),
                'externalReference': reference.text.trim(),
              });
            },
            child: const Text('تأكيد العكس'),
          ),
        ],
      ),
    );
    final draft = await Navigator.of(context).push(route);
    await route.completed;
    description.dispose();
    reference.dispose();
    if (draft == null) return;
    setState(() => _busy = true);
    try {
      await _reverseEntryRequest(entryId, {
        'idempotencyKey': 'institution-reversal-${DateTime.now().microsecondsSinceEpoch}',
        'description': draft['description'],
        'externalReference': draft['externalReference']!.isEmpty
            ? null : draft['externalReference'],
      });
      if (!mounted) return;
      setState(() { _ledger = _load(); });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إنشاء القيد العكسي مع الحفاظ على السجل الأصلي.')),
      );
    } catch (error) {
      await _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recordRefund(String orderId, Map<String, dynamic> request) async {
    if (widget.recordRefund != null) return widget.recordRefund!(orderId, request);
    final token = await _token();
    final response = await _request((client) => client.post(
      Uri.parse(
        '$apiBaseUrl/api/v1/institutions/${widget.institutionId}/finance/orders/${Uri.encodeComponent(orderId)}/refunds',
      ),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(request),
    ));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر تسجيل الاسترداد (HTTP ${response.statusCode}).');
    }
  }

  String _money(dynamic value, dynamic currency) {
    final amount = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
    return '$amount ${currency?.toString() ?? ''}';
  }

  Future<void> _showError(Object error) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Future<void> _addEntry() async {
    final amount = TextEditingController();
    final currency = TextEditingController();
    final description = TextEditingController();
    final reference = TextEditingController();
    var type = 'expense';
    var direction = 'debit';
    final idempotencyKey = 'institution-entry-${DateTime.now().microsecondsSinceEpoch}';
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة قيد مالي'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع القيد'),
                    items: const [
                      DropdownMenuItem(value: 'expense', child: Text('مصروف')),
                      DropdownMenuItem(value: 'payout', child: Text('صرف')),
                      DropdownMenuItem(value: 'adjustment', child: Text('تسوية')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'expense';
                      if (type != 'adjustment') direction = 'debit';
                    }),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: direction,
                    decoration: const InputDecoration(labelText: 'اتجاه القيد'),
                    items: [
                      const DropdownMenuItem(value: 'debit', child: Text('مدين / خروج')),
                      if (type == 'adjustment')
                        const DropdownMenuItem(value: 'credit', child: Text('دائن / دخول')),
                    ],
                    onChanged: (value) => setDialogState(() => direction = value ?? 'debit'),
                  ),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'المبلغ بالوحدة الصغرى'),
                  ),
                  TextField(
                    controller: currency,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 3,
                    decoration: const InputDecoration(labelText: 'رمز العملة (3 أحرف)'),
                  ),
                  TextField(
                    controller: description,
                    maxLength: 500,
                    decoration: const InputDecoration(labelText: 'وصف القيد'),
                  ),
                  TextField(
                    controller: reference,
                    maxLength: 200,
                    decoration: const InputDecoration(labelText: 'مرجع خارجي (اختياري)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final parsedAmount = int.tryParse(amount.text.trim());
                final code = currency.text.trim().toUpperCase();
                if (parsedAmount == null || parsedAmount <= 0 ||
                    !RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
                    description.text.trim().length < 2) return;
                Navigator.pop(dialogContext, {
                  'entryType': type,
                  'direction': direction,
                  'currencyCode': code,
                  'amountMinor': parsedAmount,
                  'idempotencyKey': idempotencyKey,
                  'description': description.text.trim(),
                  'externalReference': reference.text.trim().isEmpty ? null : reference.text.trim(),
                });
              },
              child: const Text('حفظ القيد'),
            ),
          ],
        ),
      ),
    );
    final draft = await Navigator.of(context).push(route);
    await route.completed;
    amount.dispose();
    currency.dispose();
    description.dispose();
    reference.dispose();
    if (draft == null) return;
    setState(() => _busy = true);
    try {
      await _createEntry(draft);
      if (!mounted) return;
      setState(() {
        _page = 1;
        _ledger = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل القيد المالي.')),
      );
    } catch (error) {
      await _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addRefund() async {
    final orderId = TextEditingController();
    final amount = TextEditingController();
    final currency = TextEditingController();
    final description = TextEditingController(text: 'استرداد طلب دورة');
    final reference = TextEditingController();
    final idempotencyKey = 'institution-refund-${DateTime.now().microsecondsSinceEpoch}';
    final route = DialogRoute<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تسجيل استرداد منفذ'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: orderId,
                  decoration: const InputDecoration(labelText: 'معرّف طلب الدورة (UUID)'),
                ),
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'المبلغ المسترد بالوحدة الصغرى'),
                ),
                TextField(
                  controller: currency,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 3,
                  decoration: const InputDecoration(labelText: 'رمز العملة'),
                ),
                TextField(
                  controller: description,
                  decoration: const InputDecoration(labelText: 'وصف الاسترداد'),
                ),
                TextField(
                  controller: reference,
                  decoration: const InputDecoration(labelText: 'مرجع الاسترداد الخارجي'),
                ),
                const SizedBox(height: 8),
                const Text(
                  'هذا الإجراء يسجل استرداداً تم تنفيذه مسبقاً خارج المنصة؛ لا ينفذ تحويلاً مالياً.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final parsedAmount = int.tryParse(amount.text.trim());
              final code = currency.text.trim().toUpperCase();
              if (orderId.text.trim().isEmpty || parsedAmount == null || parsedAmount <= 0 ||
                  !RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
                  description.text.trim().length < 2 || reference.text.trim().length < 2) return;
              Navigator.pop(dialogContext, {
                'orderId': orderId.text.trim(),
                'currencyCode': code,
                'amountMinor': parsedAmount.toString(),
                'description': description.text.trim(),
                'externalReference': reference.text.trim(),
              });
            },
            child: const Text('تسجيل الاسترداد'),
          ),
        ],
      ),
    );
    final draft = await Navigator.of(context).push(route);
    await route.completed;
    orderId.dispose();
    amount.dispose();
    currency.dispose();
    description.dispose();
    reference.dispose();
    if (draft == null) return;
    setState(() => _busy = true);
    try {
      final payload = <String, dynamic>{
        'currencyCode': draft['currencyCode'],
        'amountMinor': int.parse(draft['amountMinor']!),
        'idempotencyKey': idempotencyKey,
        'description': draft['description'],
        'externalReference': draft['externalReference'],
      };
      await _recordRefund(draft['orderId']!, payload);
      if (!mounted) return;
      setState(() {
        _page = 1;
        _ledger = _load();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل الاسترداد وتحديث حالة الطلب.')),
      );
    } catch (error) {
      await _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canAccess) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('السجل المالي للمؤسسة')),
          body: const Center(child: Text('لا تملك صلاحية الوصول إلى مالية المؤسسة.')),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('السجل المالي للمؤسسة'),
          actions: [
            IconButton(
              tooltip: 'تحديث السجل المالي',
              onPressed: _busy ? null : () => setState(() { _ledger = _load(); }),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _ledger,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _ledger = _load();
                          });
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final data = snapshot.data ?? const <String, dynamic>{};
            final balances = (data['currencyBalances'] as List? ?? const [])
                .whereType<Map>()
                .map((value) => Map<String, dynamic>.from(value))
                .toList();
            final currencyCodes = <String>{
              ...balances.map((balance) => balance['currencyCode']?.toString() ?? ''),
            }..remove('');
            if (_currency != null) currencyCodes.add(_currency!);
            final entries = (data['entries'] as List? ?? const [])
                .whereType<Map>()
                .map((value) => Map<String, dynamic>.from(value))
                .toList();
            final total = (data['totalEntries'] as num?)?.toInt() ?? entries.length;
            final page = (data['page'] as num?)?.toInt() ?? _page;
            final pageSize = (data['pageSize'] as num?)?.toInt() ?? 25;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(widget.institutionName, style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 8),
                        const Text('الأرصدة منفصلة حسب العملة؛ لا يتم جمع عملات مختلفة أو تحويلها تلقائياً.'),
                        const SizedBox(height: 12),
                        if (balances.isEmpty)
                          const Text('لا توجد أرصدة مسجلة بعد.')
                        else
                          for (final balance in balances)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.account_balance_wallet_outlined),
                              title: Text(balance['currencyCode']?.toString() ?? ''),
                              trailing: Text(
                                _money(balance['balanceMinor'], balance['currencyCode']),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String?>(
                            isExpanded: true,
                            value: _currency,
                            decoration: const InputDecoration(
                              labelText: 'العملة',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('كل العملات'),
                              ),
                              for (final code in (currencyCodes.toList()..sort()))
                                DropdownMenuItem<String?>(
                                  value: code,
                                  child: Text(code),
                                ),
                            ],
                            onChanged: _busy ? null : (value) => setState(() {
                              _currency = value;
                              _page = 1;
                              _ledger = _load();
                            }),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () async {
                            final lastAllowed = _toDate ?? DateTime(2100);
                            final candidate = _fromDate ?? DateTime.now();
                            final initial = candidate.isAfter(lastAllowed) ? lastAllowed : candidate;
                            final selected = await showDatePicker(
                              context: context,
                              initialDate: initial,
                              firstDate: DateTime(2000),
                              lastDate: lastAllowed,
                              helpText: 'تاريخ بداية السجل',
                            );
                            if (selected != null && mounted) {
                              setState(() {
                                _fromDate = DateTime(selected.year, selected.month, selected.day);
                                _page = 1;
                                _ledger = _load();
                              });
                            }
                          },
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(_fromDate == null
                              ? 'من تاريخ'
                              : 'من ${_fromDate!.toIso8601String().substring(0, 10)}'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () async {
                            final firstAllowed = _fromDate ?? DateTime(2000);
                            final candidate = _toDate ?? DateTime.now();
                            final initial = candidate.isBefore(firstAllowed) ? firstAllowed : candidate;
                            final selected = await showDatePicker(
                              context: context,
                              initialDate: initial,
                              firstDate: firstAllowed,
                              lastDate: DateTime(2100),
                              helpText: 'تاريخ نهاية السجل',
                            );
                            if (selected != null && mounted) {
                              setState(() {
                                _toDate = DateTime(selected.year, selected.month, selected.day);
                                _page = 1;
                                _ledger = _load();
                              });
                            }
                          },
                          icon: const Icon(Icons.event_outlined),
                          label: Text(_toDate == null
                              ? 'إلى تاريخ'
                              : 'إلى ${_toDate!.toIso8601String().substring(0, 10)}'),
                        ),
                        if (_currency != null || _fromDate != null || _toDate != null)
                          TextButton(
                            onPressed: _busy ? null : () => setState(() {
                              _currency = null;
                              _fromDate = null;
                              _toDate = null;
                              _page = 1;
                              _ledger = _load();
                            }),
                            child: const Text('مسح الفلاتر'),
                          ),
                      ],
                    ),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _addEntry,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة مصروف أو تسوية'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _addRefund,
                      icon: const Icon(Icons.assignment_return_outlined),
                      label: const Text('تسجيل استرداد منفذ'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () async {
                        setState(() => _busy = true);
                        try {
                          await _exportStatement();
                        } catch (error) {
                          await _showError(error);
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                      icon: const Icon(Icons.file_download_outlined),
                      label: const Text('تصدير CSV'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('حركة الحسابات • $total قيد', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (entries.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('لا توجد قيود مالية في هذا النطاق بعد.'),
                    ),
                  )
                else
                  for (final entry in entries)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          entry['direction'] == 'credit'
                              ? Icons.south_west
                              : Icons.north_east,
                          color: entry['direction'] == 'credit'
                              ? Colors.green
                              : Theme.of(context).colorScheme.error,
                        ),
                        title: Text(entry['description']?.toString() ?? 'قيد مالي'),
                        subtitle: Text(
                          '${entry['accountName'] ?? entry['entryType']} • ${entry['currencyCode']} • ${entry['status'] ?? 'posted'}'
                          '${entry['entryType']}'
                          '${entry['academyId'] == null ? '' : ' • ${entry['academyId']}'}'
                          '${entry['externalReference'] == null ? '' : ' • مرجع: ${entry['externalReference']}'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${entry['direction'] == 'credit' ? '+' : '−'}${_money(entry['amountMinor'], entry['currencyCode'])}',
                              textAlign: TextAlign.end,
                            ),
                            if (entry['status'] != 'reversed' &&
                                const ['expense', 'payout', 'adjustment'].contains(entry['entryType']) &&
                                entry['reversalOfEntryId'] == null)
                              IconButton(
                                tooltip: 'عكس القيد',
                                onPressed: _busy ? null : () => _reverseEntry(entry),
                                icon: const Icon(Icons.undo),
                              ),
                          ],
                        ),
                      ),
                    ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy || page <= 1
                          ? null
                          : () => setState(() {
                                _page = page - 1;
                                _ledger = _load();
                              }),
                      icon: const Icon(Icons.chevron_right),
                      label: const Text('السابق'),
                    ),
                    Text('الصفحة $page'),
                    OutlinedButton.icon(
                      onPressed: _busy || entries.length < pageSize || page * pageSize >= total
                          ? null
                          : () => setState(() {
                                _page = page + 1;
                                _ledger = _load();
                              }),
                      icon: const Icon(Icons.chevron_left),
                      label: const Text('التالي'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
