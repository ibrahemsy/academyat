import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CreatorPayoutRequestsLoader = Future<List<Map<String, dynamic>>> Function({required String status});
typedef CreatorPayoutReviewAction = Future<void> Function(
  String id,
  String status,
  String? providerReference,
);

class CreatorPayoutRequestsPage extends StatefulWidget {
  const CreatorPayoutRequestsPage({
    super.key,
    this.loadRequests,
    this.loadAccessToken,
    this.reviewAction,
  });

  final CreatorPayoutRequestsLoader? loadRequests;
  final Future<String?> Function()? loadAccessToken;
  final CreatorPayoutReviewAction? reviewAction;
  @override
  State<CreatorPayoutRequestsPage> createState() => _CreatorPayoutRequestsPageState();
}

class _CreatorPayoutRequestsPageState extends State<CreatorPayoutRequestsPage> {
  final _auth = AuthService();
  List<Map<String, dynamic>> _requests = [];
  bool _loading = true;
  String? _error;
  String _filter = 'requested';
  String? _saving;
  int _loadGeneration = 0;

  Future<String> _token() async {
    final token = await (widget.loadAccessToken?.call() ?? _auth.ensureAccessToken());
    if (token == null || token.isEmpty) throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    return token;
  }

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    setState(() { _loading = true; _error = null; });
    try {
      final injected = widget.loadRequests;
      if (injected != null) {
        final rows = await injected(status: _filter);
        if (!mounted || generation != _loadGeneration) return;
        setState(() {
          _requests = rows;
          _loading = false;
        });
        return;
      }
      final token = await _token();
      if (!mounted || generation != _loadGeneration) return;
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/creator-payout-requests')
          .replace(queryParameters: {'status': _filter, 'limit': '100', 'offset': '0'});
      final response = await http.get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
      if (response.statusCode == 403) throw Exception('هذه الشاشة متاحة للمدير العام فقط.');
      if (response.statusCode != 200) throw Exception('تعذر تحميل الطلبات (HTTP ${response.statusCode}).');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['requests'] is! List) throw const FormatException('استجابة الطلبات غير صحيحة.');
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _requests = (decoded['requests'] as List).whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; });
    }
  }

  String _amount(Map<String, dynamic> row) =>
      '${row['amountMinor'] ?? 0} ${row['currencyCode'] ?? ''} (وحدة صغرى)';

  String _statusLabel(String? value) => switch (value) {
    'requested' => 'طلب جديد',
    'under_review' => 'قيد المراجعة',
    'approved' => 'معتمد',
    'processing' => 'قيد التحويل',
    'paid' => 'مدفوع',
    'rejected' => 'مرفوض',
    'failed' => 'فشل التحويل',
    'cancelled' => 'ملغى',
    _ => value ?? '—',
  };

  String _date(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return '—';
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _review(Map<String, dynamic> row, String status) async {
    final id = row['id']?.toString();
    if (id == null || id.isEmpty || _saving != null) return;
    var providerReference = row['providerPayoutReference']?.toString() ?? '';
    final requiresReference = status == 'paid';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحديث حالة طلب السحب'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('الحالة الجديدة: $status'),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: providerReference,
              onChanged: (value) => providerReference = value,
              decoration: InputDecoration(
                labelText: 'مرجع التحويل ${requiresReference ? '(مطلوب)' : '(اختياري)'}',
                helperText: 'أدخل مرجع عملية التحويل لدى مزود الدفع، ولا تدخل بيانات سرية.',
                border: const OutlineInputBorder(),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              if (requiresReference && providerReference.trim().isEmpty) return;
              Navigator.pop(dialogContext, true);
            }, child: const Text('تأكيد')),
          ],
        ),
      ),
    );
    providerReference = providerReference.trim();
    if (accepted != true || !mounted) return;
    setState(() => _saving = id);
    try {
      final injectedReview = widget.reviewAction;
      if (injectedReview != null) {
        await injectedReview(id, status, providerReference.isEmpty ? null : providerReference);
      } else {
        final token = await _token();
        if (!mounted) return;
        final response = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/admin/creator-payout-requests/${Uri.encodeComponent(id)}/review'),
          headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'status': status,
            'providerPayoutReference': providerReference.isEmpty ? null : providerReference,
          }),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 204) {
          final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
          final code = body is Map ? body['code']?.toString() : null;
          throw Exception(code == 'invalid_payout_transition'
              ? 'لا يسمح بالانتقال من الحالة الحالية إلى الحالة المطلوبة.'
              : code == 'payout_balance_no_longer_available'
                  ? 'لم يعد الرصيد كافياً لتأكيد الدفع.'
                  : code ?? 'تعذر تحديث الطلب (HTTP ${response.statusCode}).');
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث طلب السحب.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  List<Widget> _actions(Map<String, dynamic> row) {
    final status = row['status']?.toString() ?? '';
    final actions = switch (status) {
      'requested' => const [('under_review', 'بدء المراجعة'), ('rejected', 'رفض')],
      'under_review' => const [('approved', 'اعتماد'), ('rejected', 'رفض')],
      'approved' => const [('processing', 'بدء التحويل'), ('rejected', 'رفض')],
      'processing' => const [('paid', 'تأكيد الدفع'), ('failed', 'فشل التحويل')],
      _ => const <(String, String)>[],
    };
    return actions.map((action) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: OutlinedButton(
        onPressed: _saving == null ? () => _review(row, action.$1) : null,
        child: Text(action.$2),
      ),
    )).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('طلبات سحب أرباح المنشئين'),
          actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: DropdownButtonFormField<String>(
              value: _filter,
              decoration: const InputDecoration(labelText: 'تصفية حسب الحالة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'requested', child: Text('طلبات جديدة')),
                DropdownMenuItem(value: 'under_review', child: Text('قيد المراجعة')),
                DropdownMenuItem(value: 'approved', child: Text('معتمدة')),
                DropdownMenuItem(value: 'processing', child: Text('قيد التحويل')),
                DropdownMenuItem(value: 'paid', child: Text('مدفوعة')),
                DropdownMenuItem(value: 'rejected', child: Text('مرفوضة')),
                DropdownMenuItem(value: 'failed', child: Text('فشل التحويل')),
                DropdownMenuItem(value: 'cancelled', child: Text('ملغاة')),
              ],
              onChanged: _loading ? null : (value) {
                if (value == null) return;
                setState(() => _filter = value);
                _load();
              },
            ),
          ),
          if (_error != null) Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
          Expanded(child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _requests.isEmpty
                  ? const Center(child: Text('لا توجد طلبات بهذه الحالة.'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: _requests.length,
                      itemBuilder: (context, index) {
                        final row = _requests[index];
                        return Card(child: ExpansionTile(
                          leading: const Icon(Icons.account_balance_wallet_outlined),
                          title: Text('${row['email'] ?? 'منشئ'} • ${_amount(row)}'),
                          subtitle: Text('${row['publicSlug'] ?? ''} • ${_statusLabel(row['status']?.toString())} • ${_date(row['createdAt'])}'),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [
                            ListTile(title: const Text('طريقة الاستلام'), subtitle: Text('${row['payoutProvider'] ?? '—'}')),
                            ListTile(title: const Text('مرجع الوجهة'), subtitle: SelectableText('${row['destinationReference'] ?? '—'}')),
                            ListTile(title: const Text('مرجع التحويل'), subtitle: SelectableText('${row['providerPayoutReference'] ?? 'لم يسجل بعد'}')),
                            if (_saving == row['id']) const LinearProgressIndicator(),
                            Wrap(alignment: WrapAlignment.start, children: _actions(row)),
                          ],
                        ));
                      },
                    )),
        ]),
      ),
    );
  }
}
