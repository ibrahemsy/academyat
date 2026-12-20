import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../models/pricing.dart';
import '../../services/auth_service.dart';

class StudentWalletPage extends StatefulWidget {
  const StudentWalletPage({super.key, this.httpClient, this.loadAccessToken});

  final http.Client? httpClient;
  final Future<String?> Function()? loadAccessToken;

  @override
  State<StudentWalletPage> createState() => _StudentWalletPageState();
}

class _StudentWalletPageState extends State<StudentWalletPage> {
  final _auth = AuthService();
  late Future<Map<String, dynamic>> _snapshot;

  @override
  void initState() {
    super.initState();
    _snapshot = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final token = widget.loadAccessToken != null
        ? await widget.loadAccessToken!.call()
        : await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً لعرض المحفظة.');
    }

    final client = widget.httpClient ?? http.Client();
    try {
      final response = await client.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/wallet'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode == 403) {
        throw Exception('لا تملك صلاحية الوصول إلى محفظة الطالب.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل المحفظة (HTTP ${response.statusCode}).');
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('صيغة بيانات المحفظة غير صحيحة.');
      }
      final balances = decoded['balances'];
      final transactions = decoded['transactions'];
      if (balances is! List || transactions is! List) {
        throw const FormatException('بيانات أرصدة المحفظة أو حركاتها غير مكتملة.');
      }
      return Map<String, dynamic>.from(decoded);
    } finally {
      if (widget.httpClient == null) client.close();
    }
  }

  void _refresh() {
    setState(() => _snapshot = _load());
  }

  String _sourceLabel(String source, String entryType) {
    if (source == 'admin_credit') return 'إضافة رصيد معتمدة من الإدارة';
    if (source == 'course_purchase') return 'شراء دورة تعليمية';
    return entryType == 'credit' ? 'إضافة رصيد' : 'حركة خصم';
  }

  String _dateLabel(dynamic value) {
    final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
    if (date == null) return 'التاريخ غير متاح';
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day/$month/${date.year} — $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('محفظتي'),
          actions: [
            IconButton(
              tooltip: 'تحديث الرصيد',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _snapshot,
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
                      const Icon(Icons.account_balance_wallet_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final data = snapshot.data ?? const <String, dynamic>{};
            final balances = (data['balances'] as List? ?? const [])
                .whereType<Map>()
                .map((value) => Map<String, dynamic>.from(value))
                .toList();
            final transactions = (data['transactions'] as List? ?? const [])
                .whereType<Map>()
                .map((value) => Map<String, dynamic>.from(value))
                .toList();

            return RefreshIndicator(
              onRefresh: () async => _refresh(),
              child: ListView(
                padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 20),
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.centerRight,
                        end: Alignment.bottomLeft,
                        colors: [Color(0xFF173B68), Color(0xFF2457A7), Color(0xFF168C83)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'محفظتك التعليمية',
                                style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'تابع أرصدتك وحركاتك المالية المرتبطة بالتسجيل في الدورات.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 40),
                      ],
                    ),
                  ),
                  Text('الأرصدة المتاحة', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 10),
                  if (balances.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text(
                          'لا يوجد رصيد مسجل في المحفظة حالياً. تظهر العملات بعد إضافة رصيد معتمد من إدارة المنصة.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  for (final balance in balances)
                    Card(
                      elevation: 0,
                      color: Colors.white,
                      margin: const EdgeInsets.only(bottom: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: Color(0xFFE5EAF1)),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        leading: Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5F5EF),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF16845D)),
                        ),
                        title: Text(
                          formatMinorAmount(
                            (balance['balanceMinor'] as num?)?.toInt() ?? 0,
                            balance['currencyCode']?.toString() ?? '',
                          ),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        subtitle: Text('آخر تحديث: ${_dateLabel(balance['updatedAt'])}'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'إضافة الرصيد تتم حالياً بواسطة إدارة المنصة مع تسجيل مرجع العملية. لا يوجد ربط تلقائي ببطاقات مصرفية أو شحن ذاتي في هذا الإصدار.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('آخر الحركات', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  if (transactions.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text('لا توجد حركات مالية مسجلة بعد.'),
                      ),
                    ),
                  for (final item in transactions)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          item['entryType'] == 'credit'
                              ? Icons.add_circle_outline
                              : Icons.shopping_bag_outlined,
                          color: item['entryType'] == 'credit'
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.error,
                        ),
                        title: Text(
                          _sourceLabel(
                            item['source']?.toString() ?? '',
                            item['entryType']?.toString() ?? '',
                          ),
                        ),
                        subtitle: Text(
                          '${item['note'] ?? ''}\n${_dateLabel(item['createdAt'])}',
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          '${item['entryType'] == 'credit' ? '+' : '−'}${formatMinorAmount(
                            (item['amountMinor'] as num?)?.toInt() ?? 0,
                            item['currencyCode']?.toString() ?? '',
                          )}',
                          textAlign: TextAlign.end,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
