import 'package:flutter/material.dart';
import 'creator_finance_page.dart';
import '../auth/auth_page.dart';

typedef CreatorEarningsLoader = Future<Map<String, dynamic>> Function();

class CreatorEarningsPage extends StatefulWidget {
  const CreatorEarningsPage({super.key, this.loadEarnings, this.loadFinance});

  final CreatorEarningsLoader? loadEarnings;
  final CreatorFinanceLoader? loadFinance;

  @override
  State<CreatorEarningsPage> createState() => _CreatorEarningsPageState();
}

class _CreatorEarningsPageState extends State<CreatorEarningsPage> {
  bool _loading = true;
  String? _message;
  List<Map<String, dynamic>> _commissions = [];
  List<Map<String, dynamic>> _payouts = [];

  @override
  void initState() {
    super.initState();
    if (widget.loadEarnings != null) _load();
  }

  List<Map<String, dynamic>> _records(dynamic value) => value is List
      ? value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _load() async {
    final injected = widget.loadEarnings;
    if (injected == null || !mounted) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final data = await injected();
      if (!mounted) return;
      setState(() {
        _commissions = _records(data['commissions']);
        _payouts = _records(data['payouts']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loadEarnings == null) {
      return CreatorFinancePage(loadFinance: widget.loadFinance);
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الأرباح والتسويات'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load,
            ),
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
