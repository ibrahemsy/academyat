import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class StudentWalletCreditPage extends StatefulWidget {
  const StudentWalletCreditPage({
    super.key,
    this.httpClient,
    this.loadAccessToken,
    this.readStoredValue,
    this.writeStoredValue,
    this.deleteStoredValue,
  });

  final http.Client? httpClient;
  final Future<String?> Function()? loadAccessToken;
  final Future<String?> Function(String key)? readStoredValue;
  final Future<void> Function(String key, String value)? writeStoredValue;
  final Future<void> Function(String key)? deleteStoredValue;

  @override
  State<StudentWalletCreditPage> createState() => _StudentWalletCreditPageState();
}

class _StudentWalletCreditPageState extends State<StudentWalletCreditPage> {
  static const _pendingCreditStorageKey = 'admin-wallet-credit-pending-v1';
  static const _secureStorage = FlutterSecureStorage();

  final _auth = AuthService();
  final _formKey = GlobalKey<FormState>();
  final _userId = TextEditingController();
  final _currency = TextEditingController();
  final _amountMinor = TextEditingController();
  final _note = TextEditingController();
  final _reference = TextEditingController();

  bool _busy = false;
  String? _message;
  bool _messageIsError = false;
  String? _idempotencyKey;
  String? _draftSignature;

  @override
  void dispose() {
    _userId.dispose();
    _currency.dispose();
    _amountMinor.dispose();
    _note.dispose();
    _reference.dispose();
    super.dispose();
  }

  String _newIdempotencyKey() => List.generate(
        32,
        (_) => math.Random.secure().nextInt(16).toRadixString(16),
      ).join();

  Future<String?> _readPendingCredit() => widget.readStoredValue?.call(
        _pendingCreditStorageKey,
      ) ?? _secureStorage.read(key: _pendingCreditStorageKey);

  Future<void> _writePendingCredit(String value) =>
      widget.writeStoredValue?.call(_pendingCreditStorageKey, value) ??
      _secureStorage.write(key: _pendingCreditStorageKey, value: value);

  Future<void> _deletePendingCredit() =>
      widget.deleteStoredValue?.call(_pendingCreditStorageKey) ??
      _secureStorage.delete(key: _pendingCreditStorageKey);

  Future<void> _submit() async {
    if (_busy || !_formKey.currentState!.validate()) return;

    final userId = _userId.text.trim().toLowerCase();
    final currency = _currency.text.trim().toUpperCase();
    final amount = int.parse(_amountMinor.text.trim());
    final note = _note.text.trim();
    final reference = _reference.text.trim();
    final signature = jsonEncode([userId, currency, amount, note, reference]);

    setState(() {
      _busy = true;
      _message = null;
    });

    try {
      if (_idempotencyKey == null) {
        final pendingJson = await _readPendingCredit();
        if (pendingJson != null) {
          dynamic pending;
          try {
            pending = jsonDecode(pendingJson);
          } on FormatException {
            throw Exception(
              'توجد محاولة إضافة رصيد محفوظة محلياً لكن بيانات حمايتها غير قابلة للقراءة. لا تبدأ عملية جديدة قبل مراجعة سجل المحفظة.',
            );
          }
          if (pending is! Map ||
              pending['idempotencyKey'] is! String ||
              pending['signature'] is! String ||
              (pending['idempotencyKey'] as String).length < 8) {
            throw Exception(
              'توجد محاولة إضافة رصيد محفوظة محلياً لكن بيانات حمايتها غير مكتملة. لا تبدأ عملية جديدة قبل مراجعة سجل المحفظة.',
            );
          }
          _idempotencyKey = pending['idempotencyKey'] as String;
          _draftSignature = pending['signature'] as String;
        }
      }

      if (_idempotencyKey != null && _draftSignature != signature) {
        setState(() {
          _message = 'هناك محاولة سابقة لم تتأكد نتيجتها. أعد المحاولة بالبيانات نفسها قبل تغييرها حتى لا يُسجل الرصيد مرتين.';
          _messageIsError = true;
        });
        return;
      }

      if (_idempotencyKey == null) {
        _idempotencyKey = _newIdempotencyKey();
        _draftSignature = signature;
        await _writePendingCredit(jsonEncode({
          'idempotencyKey': _idempotencyKey,
          'signature': signature,
        }));
      }

      final token = widget.loadAccessToken != null
          ? await widget.loadAccessToken!.call()
          : await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }

      final client = widget.httpClient ?? http.Client();
      late final http.Response response;
      try {
        response = await client.post(
          Uri.parse('$apiBaseUrl/api/v1/admin/users/$userId/wallet/credits'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'currencyCode': currency,
            'amountMinor': amount,
            'idempotencyKey': _idempotencyKey,
            'note': note,
            'externalReference': reference.isEmpty ? null : reference,
          }),
        ).timeout(const Duration(seconds: 20));
      } finally {
        if (widget.httpClient == null) client.close();
      }

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }

      dynamic body;
      try {
        body = response.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        throw const FormatException(
          'تعذر قراءة استجابة الخادم. أعد المحاولة بنفس بيانات الطلب لتجنب تسجيل الإضافة مرتين.',
        );
      }

      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        final message = switch (code) {
          'active_student_not_found' => 'لم يُعثر على طالب نشط بهذا المعرّف.',
          'wallet_currency_not_allowed' => 'هذه العملة غير مفعّلة في قائمة العملات المعتمدة.',
          'idempotency_key_conflict' => 'تعارض مفتاح العملية مع إضافة رصيد سابقة.',
          'invalid_wallet_credit' => 'تحقق من معرّف الطالب والعملة والمبلغ والسبب ومرجع العملية.',
          _ => response.statusCode == 403
              ? 'هذه العملية متاحة للمسؤول العام فقط.'
              : response.statusCode == 503
                  ? 'قاعدة بيانات المحفظة أو قائمة العملات غير مهيأة.'
                  : 'تعذر إضافة الرصيد (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }

      if (body is! Map ||
          body['transactionId'] is! String ||
          body['balanceMinor'] is! num) {
        throw const FormatException(
          'استجابة إضافة الرصيد غير مكتملة. احتفظ بمفتاح العملية وأعد المحاولة.',
        );
      }

      await _deletePendingCredit();
      if (!mounted) return;
      setState(() {
        _message =
            'تم تسجيل إضافة الرصيد. رقم الحركة: ${body['transactionId']} — الرصيد الجديد: ${body['balanceMinor']} $currency.';
        _messageIsError = false;
        _idempotencyKey = null;
        _draftSignature = null;
        _amountMinor.clear();
        _note.clear();
        _reference.clear();
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = error.toString().replaceFirst('Exception: ', '');
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('إضافة رصيد لمحفظة طالب')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'هذه العملية تسجل رصيداً معتمداً يدوياً بعد التحقق من استلام المبلغ خارج المنصة. لا تنفذ تحويلاً مصرفياً ولا تشحن الرصيد من بطاقة.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _userId,
                    decoration: const InputDecoration(
                      labelText: 'معرّف حساب الطالب (UUID)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final id = value?.trim() ?? '';
                      return uuid.hasMatch(id) ? null : 'أدخل UUID صحيحاً لحساب الطالب.';
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _currency,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 3,
                    decoration: const InputDecoration(
                      labelText: 'رمز العملة (ISO 4217)',
                      hintText: 'USD',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => RegExp(r'^[A-Za-z]{3}$')
                            .hasMatch(value?.trim() ?? '')
                        ? null
                        : 'أدخل رمز عملة مكوناً من ثلاثة أحرف.',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _amountMinor,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'المبلغ بأصغر وحدة نقدية',
                      helperText: 'مثال: 12500 يعني 125.00 عند استخدام وحدتين عشريتين.',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final amount = int.tryParse(value?.trim() ?? '');
                      return amount != null && amount > 0
                          ? null
                          : 'أدخل مبلغاً صحيحاً أكبر من الصفر.';
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _note,
                    minLines: 2,
                    maxLines: 3,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'سبب إضافة الرصيد',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final note = value?.trim() ?? '';
                      return note.length >= 2 ? null : 'أدخل سبباً واضحاً لإضافة الرصيد.';
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _reference,
                    maxLength: 200,
                    decoration: const InputDecoration(
                      labelText: 'مرجع إيصال أو عملية التحصيل (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add_card),
                    label: const Text('اعتماد إضافة الرصيد'),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _messageIsError
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
