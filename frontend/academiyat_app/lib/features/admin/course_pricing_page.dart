import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Academy-admin price editor. Prices are always read and written on the server;
/// the client never supplies a checkout total.
class CoursePricingPage extends StatefulWidget {
  const CoursePricingPage({required this.apiBaseUrl, super.key});
  final String apiBaseUrl;

  @override
  State<CoursePricingPage> createState() => _CoursePricingPageState();
}

class _CoursePricingPageState extends State<CoursePricingPage> {
  final _academy = TextEditingController();
  final _course = TextEditingController();
  final _currency = TextEditingController(text: 'USD');
  final _country = TextEditingController();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  final _storage = const FlutterSecureStorage();
  bool _busy = false;
  String? _message;
  Map<String, dynamic>? _current;

  @override
  void dispose() {
    _academy.dispose();
    _course.dispose();
    _currency.dispose();
    _country.dispose();
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) throw Exception('انتهت جلسة الدخول؛ سجّل الدخول مجدداً.');
    return {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};
  }

  String get _scope => '/api/v1/admin/academies/${Uri.encodeComponent(_academy.text.trim())}/courses/${Uri.encodeComponent(_course.text.trim())}/price';

  Future<void> _load() async {
    if (_academy.text.trim().isEmpty || _course.text.trim().isEmpty || _currency.text.trim().length != 3) {
      setState(() => _message = 'أدخل معرّف الأكاديمية والدورة ورمز العملة من ثلاثة أحرف.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final uri = Uri.parse('${widget.apiBaseUrl}$_scope').replace(queryParameters: {
        'currency': _currency.text.trim().toUpperCase(),
        if (_country.text.trim().isNotEmpty) 'country': _country.text.trim().toUpperCase(),
      });
      final response = await http.get(uri, headers: await _headers()).timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        setState(() { _current = null; _message = 'لا يوجد سعر حالي لهذا النطاق؛ يمكنك إنشاء السعر أدناه.'; });
      } else if (response.statusCode != 200) {
        throw Exception('تعذر تحميل السعر (HTTP ${response.statusCode}).');
      } else {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is! Map) throw const FormatException('استجابة السعر غير صحيحة.');
        setState(() {
          _current = Map<String, dynamic>.from(data);
          final minor = _current!['amountMinor'];
          if (minor is num) _amount.text = (minor / 100).toStringAsFixed(2);
          _message = 'تم تحميل السعر الحالي.';
        });
      }
    } catch (error) {
      setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final amount = num.tryParse(_amount.text.trim().replaceAll(',', '.'));
    if (_academy.text.trim().isEmpty || _course.text.trim().isEmpty ||
        !RegExp(r'^[A-Za-z]{3}$').hasMatch(_currency.text.trim()) ||
        (_country.text.trim().isNotEmpty && !RegExp(r'^[A-Za-z]{2}$').hasMatch(_country.text.trim())) ||
        amount == null || amount <= 0 || _reason.text.trim().length < 3) {
      setState(() => _message = 'تحقق من المعرّفات والعملة والبلد والمبلغ وسبب تغيير السعر.');
      return;
    }
    final minor = (amount * 100).round();
    if (minor <= 0) {
      setState(() => _message = 'المبلغ بعد التحويل إلى أصغر وحدة نقدية يجب أن يكون موجباً.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final response = await http.put(
        Uri.parse('${widget.apiBaseUrl}$_scope'),
        headers: await _headers(),
        body: jsonEncode({
          'currencyCode': _currency.text.trim().toUpperCase(),
          'amountMinor': minor,
          'countryCode': _country.text.trim().isEmpty ? null : _country.text.trim().toUpperCase(),
          'reason': _reason.text.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('رفض الخادم تحديث السعر (HTTP ${response.statusCode}): ${utf8.decode(response.bodyBytes)}');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      setState(() {
        _current = data is Map ? Map<String, dynamic>.from(data) : null;
        _message = 'تم حفظ السعر وتسجيل سبب التعديل في سجل التدقيق.';
      });
    } catch (error) {
      setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController controller, {String? hint, TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('تسعير الدورات')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('إدارة السعر المعتمد', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text('يُحفظ السعر في الخادم بوحدات العملة الصغرى. لا يمكن للطالب إرسال مبلغ الدفع أو تغييره من التطبيق.'),
          const SizedBox(height: 18),
          _field('معرّف الأكاديمية', _academy),
          _field('معرّف الدورة', _course),
          _field('رمز العملة (ISO 4217)', _currency, hint: 'USD'),
          _field('رمز البلد (اختياري ISO 3166-1)', _country, hint: 'SY'),
          OutlinedButton.icon(onPressed: _busy ? null : _load, icon: const Icon(Icons.search), label: const Text('تحميل السعر الحالي')),
          if (_current != null) Card(
            child: ListTile(
              title: Text('السعر الحالي: ${_current!['amountMinor'] ?? '—'} ${_current!['currencyCode'] ?? ''}'),
              subtitle: Text('البلد: ${_current!['countryCode'] ?? 'عام'} • إصدار: ${_current!['version'] ?? '—'}'),
            ),
          ),
          const Divider(height: 28),
          _field('السعر الجديد بوحدة العملة الرئيسية', _amount, hint: 'مثال: 19.99', keyboard: const TextInputType.numberWithOptions(decimal: true)),
          _field('سبب تغيير السعر (إلزامي)', _reason, hint: 'مثال: تحديث تسعيرة الفصل الجديد'),
          FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save_outlined), label: const Text('حفظ السعر المعتمد')),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_message!)),
        ],
      ),
    ),
  );
}
