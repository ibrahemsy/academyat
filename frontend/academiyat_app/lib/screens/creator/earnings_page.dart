import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

typedef CreatorEarningsLoader = Future<Map<String, dynamic>> Function();

class CreatorEarningsPage extends StatefulWidget {
  const CreatorEarningsPage({super.key, this.loadEarnings});

  final CreatorEarningsLoader? loadEarnings;

  @override
  State<CreatorEarningsPage> createState() => _CreatorEarningsPageState();
}

class _CreatorEarningsPageState extends State<CreatorEarningsPage> {
  final _auth = AuthService();
  bool _loading = true;
  String? _message;
  List<Map<String, dynamic>> _commissions = [];
  List<Map<String, dynamic>> _payouts = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _records(dynamic value) => value is List
      ? value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final injected = widget.loadEarnings;
      if (injected != null) {
        final data = await injected();
        if (!mounted) return;
        setState(() {
          _commissions = _records(data['commissions']);
          _payouts = _records(data['payouts']);
          _loading = false;
        });
        return;
      }
      final token = await _auth.readToken();
      if (token == null) throw Exception('سجّل الدخول أولاً.');

      final commissionsResp = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/creator/commissions'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      final payoutsResp = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/creator/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      if (commissionsResp.statusCode == 401 || payoutsResp.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }

      List<Map<String, dynamic>> parseList(http.Response r) {
        if (r.statusCode == 404) return const [];
        if (r.statusCode != 200) return const [];
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        final list = d is List ? d : (d is Map ? d['items'] ?? d['commissions'] ?? d['payouts'] : null);
        if (list is! List) return const [];
        return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }

      setState(() {
        _commissions = parseList(commissionsResp);
        _payouts = parseList(payoutsResp);
        if (commissionsResp.statusCode == 404 && payoutsResp.statusCode == 404) {
          _message =
              'واجهات العمولات والتسويات غير مفعّلة على الخادم بعد (جداول marketplace جاهزة في قاعدة البيانات).';
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأرباح والتسويات'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_message != null) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.info_outline),
                        title: Text(_message!),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text('العمولات', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (_commissions.isEmpty)
                    const Text('لا توجد قيود عمولة.')
                  else
                    ..._commissions.map((c) => Card(
                          child: ListTile(
                            title: Text('${c['creatorAmountMinor'] ?? c['amountMinor'] ?? '—'} ${c['currencyCode'] ?? ''}'),
                            subtitle: Text('الحالة: ${c['status'] ?? '—'}'),
                          ),
                        )),
                  const SizedBox(height: 24),
                  Text('طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (_payouts.isEmpty)
                    const Text('لا توجد طلبات سحب.')
                  else
                    ..._payouts.map((p) => Card(
                          child: ListTile(
                            title: Text('${p['amountMinor'] ?? '—'} ${p['currencyCode'] ?? ''}'),
                            subtitle: Text('الحالة: ${p['status'] ?? '—'}'),
                          ),
                        )),
                  const SizedBox(height: 24),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                      );
                      _load();
                    },
                    child: const Text('الحساب'),
                  ),
                ],
              ),
      ),
    );
  }
}
