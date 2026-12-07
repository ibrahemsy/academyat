import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'platform_subscription_purchase_page.dart';

const _subscriptionTokenStorage = FlutterSecureStorage();
const _subscriptionApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class PlatformSubscriptionPage extends StatefulWidget {
  const PlatformSubscriptionPage({super.key});

  @override
  State<PlatformSubscriptionPage> createState() =>
      _PlatformSubscriptionPageState();
}

class _PlatformSubscriptionPageState extends State<PlatformSubscriptionPage> {
  Map<String, dynamic>? _subscription;
  bool _hasSubscription = false;
  bool _loading = true;
  String? _error;
  String? _historyError;
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final token = await _subscriptionTokenStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('سجّل الدخول لعرض حالة اشتراكك ومزاياه.');
      }

      final response = await http.get(
        Uri.parse('$_subscriptionApiBaseUrl/api/v1/account/subscription'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 401) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل بيانات الاشتراك.');
      }

      final subscription = decoded['subscription'];
      if (mounted) {
        setState(() {
          _hasSubscription = decoded['hasSubscription'] == true;
          _subscription = subscription is Map
              ? Map<String, dynamic>.from(subscription)
              : null;
        });
      }

      try {
        final historyResponse = await http.get(
          Uri.parse('$_subscriptionApiBaseUrl/api/v1/account/subscription/history?page=1&pageSize=20'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        final historyDecoded = jsonDecode(utf8.decode(historyResponse.bodyBytes));
        if (historyResponse.statusCode != 200 || historyDecoded is! Map) {
          throw Exception('تعذر تحميل سجل الاشتراكات.');
        }
        if (mounted) {
          setState(() {
            _history = (historyDecoded['items'] as List? ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
            _historyError = null;
          });
        }
      } catch (historyError) {
        if (mounted) setState(() => _historyError =
            historyError.toString().replaceFirst('Exception: ', ''));
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }


  Future<void> _setCancellation(bool cancelAtPeriodEnd) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(cancelAtPeriodEnd ? 'تأكيد إلغاء التجديد' : 'إعادة تفعيل التجديد'),
        content: Text(cancelAtPeriodEnd
            ? 'سيبقى اشتراكك متاحاً حتى نهاية الفترة الحالية، ولن يتم تجديده بعدها.'
            : 'سيتم إلغاء طلب إيقاف التجديد، وسيبقى الاشتراك وفق شروط خطتك.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _subscriptionTokenStorage.read(key: 'access_token');
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.put(
        Uri.parse('$_subscriptionApiBaseUrl/api/v1/account/subscription/cancellation'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'cancelAtPeriodEnd': cancelAtPeriodEnd}),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحديث الاشتراك.'
            : 'تعذر تحديث الاشتراك.';
        throw Exception(code.toString());
      }
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(cancelAtPeriodEnd
                ? 'تم جدولة الإلغاء عند نهاية الفترة الحالية.'
                : 'تم إلغاء طلب إيقاف التجديد.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLabel(String? status) => switch (status) {
        'trialing' => 'فترة تجريبية',
        'active' => 'نشط',
        'past_due' => 'متأخر السداد',
        'paused' => 'متوقف مؤقتاً',
        'cancelled' => 'ملغى',
        'expired' => 'منتهي',
        'pending' => 'قيد الانتظار',
        'incomplete' => 'غير مكتمل',
        _ => status ?? 'غير معروف',
      };

  String _dateLabel(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'غير محدد';
    final local = parsed.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final entitlements =
        (_subscription?['entitlements'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('اشتراكي ومزايا الحساب'),
          actions: [
            IconButton(
              tooltip: 'تحديث الاشتراك',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _MessageState(
                    icon: Icons.cloud_off_outlined,
                    message: _error!,
                    action: FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  )
                : ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          if (!_hasSubscription || _subscription == null)
                            _MessageState(
                              icon: Icons.workspace_premium_outlined,
                              message: 'لا يوجد اشتراك منصة فعال مرتبط بحسابك حالياً.',
                              action: FilledButton.icon(
                                onPressed: () async {
                                  final activated = await Navigator.of(context).push<bool>(
                                    MaterialPageRoute<bool>(
                                      builder: (_) =>
                                          const PlatformSubscriptionPurchasePage(),
                                    ),
                                  );
                                  if (mounted && activated == true) _load();
                                },
                                icon: const Icon(Icons.shopping_bag_outlined),
                                label: const Text('استعراض الباقات والاشتراك'),
                              ),
                            )
                          else ...[
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.workspace_premium_outlined),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          _subscription!['planKey']?.toString() ??
                                              'الخطة الحالية',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge,
                                        ),
                                      ),
                                      Chip(
                                        label: Text(_statusLabel(
                                          _subscription!['status']?.toString(),
                                        )),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'قيمة الاشتراك: '
                                    '${_subscription!['amountMinor'] ?? 0} '
                                    '${_subscription!['currencyCode'] ?? ''} '
                                    '(بالوحدة الصغرى)',
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'بداية الفترة: '
                                    '${_dateLabel(_subscription!['currentPeriodStart'])}',
                                  ),
                                  Text(
                                    'نهاية الفترة: '
                                    '${_dateLabel(_subscription!['currentPeriodEnd'])}',
                                  ),
                                  if (_subscription!['cancelAtPeriodEnd'] == true)
                                    const Padding(
                                      padding: EdgeInsets.only(top: 10),
                                      child: Text(
                                        'تم طلب الإلغاء عند نهاية الفترة الحالية.',
                                      ),
                                    ),
                                  if (_subscription!['status'] == 'active'
                                      || _subscription!['status'] == 'trialing'
                                      || _subscription!['status'] == 'past_due')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 14),
                                      child: OutlinedButton.icon(
                                        onPressed: _loading
                                            ? null
                                            : () => _setCancellation(
                                                _subscription!['cancelAtPeriodEnd'] != true,
                                              ),
                                        icon: Icon(
                                          _subscription!['cancelAtPeriodEnd'] == true
                                              ? Icons.autorenew
                                              : Icons.event_busy_outlined,
                                        ),
                                        label: Text(
                                          _subscription!['cancelAtPeriodEnd'] == true
                                              ? 'إلغاء طلب إيقاف التجديد'
                                              : 'إيقاف التجديد عند نهاية الفترة',
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'مزايا خطتك',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 10),
                          if (entitlements.isEmpty)
                            const Text('لم تُعرّف مزايا لهذه الخطة بعد.')
                          else
                            ...entitlements.map((item) {
                              final enabled = item['enabled'] == true;
                              final quota = item['quota'];
                              return Card(
                                child: ListTile(
                                  leading: Icon(
                                    enabled ? Icons.check_circle_outline : Icons.block_outlined,
                                    color: enabled
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).colorScheme.error,
                                  ),
                                  title: Text(item['key']?.toString() ?? 'ميزة'),
                                  subtitle: quota == null
                                      ? null
                                      : Text('الحد المسموح: $quota'),
                                  trailing: Text(enabled ? 'مفعّلة' : 'غير مفعّلة'),
                                ),
                              );
                            }),
                          ],
                          const SizedBox(height: 24),
                          Text(
                            'سجل الاشتراكات',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          if (_historyError != null)
                            Text(_historyError!, style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ))
                          else if (_history.isEmpty)
                            const Text('لا يوجد سجل اشتراكات سابق لهذا الحساب.')
                          else
                            ..._history.map((item) => Card(
                              child: ListTile(
                                leading: const Icon(Icons.receipt_long_outlined),
                                title: Text(item['planKey']?.toString() ?? 'اشتراك'),
                                subtitle: Text(
                                  '${_statusLabel(item['status']?.toString())} • '
                                  '${item['provider'] ?? ''} • '
                                  '${item['amountMinor'] ?? 0} ${item['currencyCode'] ?? ''}',
                                ),
                                trailing: Text(_dateLabel(item['createdAt'])),
                              ),
                            )),
                        ],
                      ),
      ),
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
