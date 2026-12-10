import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../core/learning_helpers.dart';

class CreatorPayoutAdminPage extends StatefulWidget {
  const CreatorPayoutAdminPage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<CreatorPayoutAdminPage> createState() => _CreatorPayoutAdminPageState();
}

class _CreatorPayoutAdminPageState extends State<CreatorPayoutAdminPage> {
  static const _storage = FlutterSecureStorage();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _requests = [];
  final Set<String> _busyIds = {};
  final Map<String, String> _revealedDestinations = {};

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) throw Exception('انتهت جلسة المدير.');
    return token;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _revealedDestinations.clear();
    });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/creator-payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل طلبات السحب.');
      }
      final rows = decoded is Map ? decoded['payouts'] as List? ?? const [] : const [];
      if (mounted) setState(() => _requests = rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _revealDestination(String requestId) async {
    if (_revealedDestinations.containsKey(requestId)) {
      setState(() => _revealedDestinations.remove(requestId));
      return;
    }
    setState(() => _busyIds.add('reveal:$requestId'));
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/creator-payouts/$requestId/reveal-destination'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map || decoded['destinationReference'] is! String) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر كشف وجهة الاستلام.');
      }
      if (mounted) setState(() => _revealedDestinations[requestId] = decoded['destinationReference'] as String);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove('reveal:$requestId'));
    }
  }

  List<String> _actions(String status) => switch (status) {
    'requested' => ['under_review', 'approved', 'rejected'],
    'under_review' => ['approved', 'rejected'],
    'approved' => ['processing', 'failed', 'cancelled'],
    'processing' => ['paid', 'failed'],
    _ => [],
  };

  String _label(String status) => switch (status) {
    'requested' => 'جديد',
    'under_review' => 'قيد المراجعة',
    'approved' => 'معتمد',
    'processing' => 'قيد التحويل',
    'paid' => 'مدفوع',
    'rejected' => 'مرفوض',
    'failed' => 'فشل',
    'cancelled' => 'ملغى',
    _ => status,
  };

  String _actionLabel(String status) => switch (status) {
    'under_review' => 'بدء المراجعة',
    'approved' => 'اعتماد',
    'processing' => 'بدء التحويل',
    'paid' => 'تأكيد الدفع',
    'rejected' => 'رفض',
    'failed' => 'تسجيل فشل',
    'cancelled' => 'إلغاء',
    _ => status,
  };

  Future<void> _review(Map<String, dynamic> item, String nextStatus) async {
    final requestId = item['requestId'].toString();
    final note = TextEditingController();
    final providerReference = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('${_actionLabel(nextStatus)} – طلب سحب'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (nextStatus == 'paid')
                TextField(
                  controller: providerReference,
                  decoration: const InputDecoration(labelText: 'مرجع التحويل المؤكد (مطلوب)'),
                ),
              TextField(
                controller: note,
                maxLength: 1000,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'ملاحظة إدارية (اختيارية)'),
              ),
              if (nextStatus == 'paid')
                const Text('لا تؤكد الدفع إلا بعد التحقق من تنفيذ التحويل خارج المنصة.'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('رجوع')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأكيد')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      note.dispose();
      providerReference.dispose();
      return;
    }
    if (nextStatus == 'paid' && providerReference.text.trim().isEmpty) {
      note.dispose();
      providerReference.dispose();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('مرجع التحويل مطلوب لتأكيد الدفع.')),
      );
      return;
    }

    setState(() => _busyIds.add(requestId));
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/admin/creator-payouts/$requestId/review'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'status': nextStatus,
          'providerPayoutReference': providerReference.text.trim().isEmpty ? null : providerReference.text.trim(),
          'reviewNote': note.text.trim().isEmpty ? null : note.text.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذرت مراجعة طلب السحب.');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم تحديث حالة الطلب إلى ${_label(nextStatus)}.')),
      );
      await _load();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      note.dispose();
      providerReference.dispose();
      if (mounted) setState(() => _busyIds.remove(requestId));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('مراجعة طلبات سحب المبدعين'),
            actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
                      ],
                    ))
                  : _requests.isEmpty
                      ? const Center(child: Text('لا توجد طلبات سحب قيد المتابعة.'))
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: _requests.length,
                          itemBuilder: (context, index) {
                            final item = _requests[index];
                            final id = item['requestId'].toString();
                            final currency = item['currencyCode'].toString();
                            final status = item['status'].toString();
                            final busy = _busyIds.contains(id);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(formatMinorCurrency((item['amountMinor'] as num?)?.toInt() ?? 0, currency),
                                        style: Theme.of(context).textTheme.titleLarge),
                                    const SizedBox(height: 6),
                                    SelectableText('معرّف المبدع: ${item['creatorUserId']}'),
                                    Text('طريقة الاستلام: ${item['payoutProvider']}'),
                                    Text(item['destinationReferenceAvailable'] == true
                                        ? (_revealedDestinations.containsKey(id)
                                            ? 'وجهة الاستلام: ${_revealedDestinations[id]}'
                                            : 'وجهة الاستلام: مخفية لحماية البيانات')
                                        : 'لم تُسجّل وجهة استلام لهذا الطلب.'),
                                    if (item['destinationReferenceAvailable'] == true)
                                      Align(
                                        alignment: AlignmentDirectional.centerStart,
                                        child: TextButton.icon(
                                          onPressed: _busyIds.contains('reveal:$id') ? null : () => _revealDestination(id),
                                          icon: Icon(_revealedDestinations.containsKey(id) ? Icons.visibility_off : Icons.visibility),
                                          label: Text(_revealedDestinations.containsKey(id) ? 'إخفاء الوجهة' : 'كشف وجهة الاستلام'),
                                        ),
                                      ),
                                    Text('الحالة: ${_label(status)}'),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final action in _actions(status))
                                          OutlinedButton(
                                            onPressed: busy ? null : () => _review(item, action),
                                            child: busy
                                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                                : Text(_actionLabel(action)),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      );
}
