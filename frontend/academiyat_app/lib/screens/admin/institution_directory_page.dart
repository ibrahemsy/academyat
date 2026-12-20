import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class InstitutionDirectoryPage extends StatefulWidget {
  const InstitutionDirectoryPage({
    this.loadInstitutions,
    this.loadRecoveryCandidates,
    this.recoverOwnership,
    super.key,
  });

  final Future<List<Map<String, dynamic>>> Function()? loadInstitutions;
  final Future<List<Map<String, dynamic>>> Function(String institutionId)? loadRecoveryCandidates;
  final Future<void> Function(String institutionId, String newOwnerUserId, String reason)? recoverOwnership;

  @override
  State<InstitutionDirectoryPage> createState() => _InstitutionDirectoryPageState();
}

class _InstitutionDirectoryPageState extends State<InstitutionDirectoryPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _institutions;

  @override
  void initState() {
    super.initState();
    _institutions = _load();
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول بصلاحية المدير العام.');
    return token;
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.loadInstitutions != null) return widget.loadInstitutions!.call();
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/institutions'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('هذه الصفحة متاحة للمدير العام فقط.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل المؤسسات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة المؤسسات غير صحيحة.');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  String _name(Map<String, dynamic> item) {
    final names = item['displayName'];
    if (names is Map) {
      final ar = names['ar']?.toString().trim() ?? '';
      final en = names['en']?.toString().trim() ?? '';
      if (ar.isNotEmpty) return ar;
      if (en.isNotEmpty) return en;
    }
    return item['legalName']?.toString() ?? item['slug']?.toString() ?? 'مؤسسة';
  }

  Future<void> _recoverOwnership(Map<String, dynamic> item) async {
    final id = item['institutionId']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      final String? token;
      final List<Map<String, dynamic>> candidates;
      if (widget.loadRecoveryCandidates != null && widget.recoverOwnership != null) {
        token = null;
        candidates = await widget.loadRecoveryCandidates!(id);
      } else {
        token = await _token();
        final response = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/admin/institutions/${Uri.encodeComponent(id)}/ownership/recovery-candidates'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 200) {
          throw Exception('تعذر تحميل أعضاء المؤسسة (HTTP ${response.statusCode})');
        }
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! List) throw const FormatException('صيغة قائمة الأعضاء غير صحيحة.');
        candidates = decoded.whereType<Map>()
            .map((value) => Map<String, dynamic>.from(value)).toList();
      }
      if (!mounted) return;
      if (candidates.isEmpty) {
        throw Exception('لا يوجد عضو نشط مؤهل لتولي الملكية. أضف عضواً وفعّل عضويته أولاً.');
      }

      final reasonController = TextEditingController();
      String? selectedUserId = candidates.first['userId']?.toString();
      final route = DialogRoute<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('استعادة ملكية المؤسسة'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('المؤسسة: ${_name(item)}'),
                  const SizedBox(height: 12),
                  const Text('اختر عضواً نشطاً ليصبح المالك الجديد. سيصبح المالك السابق مديراً للمؤسسة.'),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedUserId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'المالك الجديد'),
                    items: candidates.map((candidate) {
                      final userId = candidate['userId']?.toString() ?? '';
                      final email = candidate['email']?.toString() ?? userId;
                      final role = candidate['role']?.toString() ?? '';
                      return DropdownMenuItem(
                        value: userId,
                        child: Text('$email • $role', overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                    onChanged: (value) => setDialogState(() => selectedUserId = value),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      labelText: 'سبب الاستعادة (12 حرفاً على الأقل)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const Text('سيُسجّل السبب وهوية المدير العام في سجل تدقيق المؤسسة.'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  if ((selectedUserId ?? '').isEmpty || reasonController.text.trim().length < 12) return;
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('تأكيد استعادة الملكية'),
              ),
            ],
          ),
        ),
      );
      final confirmed = await Navigator.of(context).push(route);
      await route.completed;
      if (!mounted) {
        reasonController.dispose();
        return;
      }
      final reason = reasonController.text.trim();
      reasonController.dispose();
      if (confirmed != true || selectedUserId == null) return;

      if (widget.recoverOwnership != null && widget.loadRecoveryCandidates != null) {
        await widget.recoverOwnership!(id, selectedUserId!, reason);
      } else {
        final recovery = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/admin/institutions/${Uri.encodeComponent(id)}/ownership/recover'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'newOwnerUserId': selectedUserId, 'reason': reason}),
        ).timeout(const Duration(seconds: 20));
        if (recovery.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (recovery.statusCode < 200 || recovery.statusCode >= 300) {
          throw Exception('تعذرت استعادة الملكية (HTTP ${recovery.statusCode})');
        }
      }
      if (!mounted) return;
      setState(() => _institutions = _load());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تمت استعادة ملكية المؤسسة وتسجيل العملية في سجل التدقيق.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> item, String status) async {
    final id = item['institutionId']?.toString() ?? '';
    if (id.isEmpty) return;
    final isArchive = status == 'archived';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isArchive ? 'أرشفة المؤسسة' : status == 'suspended'
            ? 'تعليق المؤسسة' : 'إعادة تفعيل المؤسسة'),
        content: Text(isArchive
            ? 'الأرشفة نهائية ولا يمكن إعادة تفعيل المؤسسة بعد ذلك. هل تريد المتابعة؟'
            : status == 'suspended'
                ? 'سيُمنع أعضاء المؤسسة من الوصول إلى مساحة المؤسسة والأكاديميات التابعة حتى إعادة التفعيل.'
                : 'ستُعاد إتاحة المؤسسة لأعضائها النشطين.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final token = await _token();
      if (!mounted) return;
      final response = await http.patch(
        Uri.parse('$apiBaseUrl/api/v1/admin/institutions/${Uri.encodeComponent(id)}/status'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'status': status}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر تحديث حالة المؤسسة (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() => _institutions = _load());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(status == 'active' ? 'تمت إعادة تفعيل المؤسسة.'
            : status == 'suspended' ? 'تم تعليق المؤسسة.' : 'تمت أرشفة المؤسسة.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة المؤسسات التعليمية'),
          actions: [
            IconButton(
              tooltip: 'تحديث القائمة',
              onPressed: () => setState(() => _institutions = _load()),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _institutions,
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
                      Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => setState(() => _institutions = _load()),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final institutions = snapshot.data ?? [];
            if (institutions.isEmpty) {
              return const Center(child: Text('لا توجد مؤسسات مسجلة حالياً.'));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: institutions.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = institutions[index];
                final status = item['status']?.toString() ?? 'unknown';
                final id = item['institutionId']?.toString() ?? '';
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.account_balance_outlined, size: 32),
                          title: Text(_name(item)),
                          subtitle: Text(
                            '${item['legalName']}\n${item['slug']} • ${item['countryCode'] ?? '—'}',
                          ),
                          isThreeLine: true,
                        ),
                        Row(
                          children: [
                            Chip(label: Text(status)),
                            const Spacer(),
                            if (status == 'active')
                              TextButton.icon(
                                onPressed: () => _recoverOwnership(item),
                                icon: const Icon(Icons.admin_panel_settings_outlined),
                                label: const Text('استعادة الملكية'),
                              ),
                            if (status == 'active')
                              TextButton.icon(
                                onPressed: () => _changeStatus(item, 'suspended'),
                                icon: const Icon(Icons.pause_circle_outline),
                                label: const Text('تعليق'),
                              ),
                            if (status == 'suspended')
                              FilledButton.tonalIcon(
                                onPressed: () => _changeStatus(item, 'active'),
                                icon: const Icon(Icons.play_circle_outline),
                                label: const Text('إعادة التفعيل'),
                              ),
                            if (status != 'archived')
                              IconButton(
                                tooltip: 'أرشفة نهائية',
                                onPressed: () => _changeStatus(item, 'archived'),
                                icon: const Icon(Icons.archive_outlined),
                              ),
                          ],
                        ),
                        SelectableText(id, style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
