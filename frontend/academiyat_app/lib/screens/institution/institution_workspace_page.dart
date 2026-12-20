import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import '../admin/academy_workspace_page.dart';

class InstitutionWorkspacePage extends StatefulWidget {
  const InstitutionWorkspacePage({this.loadMemberships, super.key});

  /// Optional data source for deterministic previews and widget tests.
  final Future<List<Map<String, dynamic>>> Function()? loadMemberships;

  @override
  State<InstitutionWorkspacePage> createState() => _InstitutionWorkspacePageState();
}

class _InstitutionWorkspacePageState extends State<InstitutionWorkspacePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _memberships;

  @override
  void initState() {
    super.initState();
    _memberships = _load();
  }

  Future<List<Map<String, dynamic>>> _load() {
    return widget.loadMemberships?.call() ?? _loadFromApi();
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/auth/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل عضويات المؤسسة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['memberships'] is! List) {
      throw const FormatException('صيغة عضويات الحساب غير صحيحة');
    }
    return (decoded['memberships'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((m) {
          final role = m['role']?.toString() ?? '';
          return m['status'] == 'active' &&
              (role == 'academy_admin' || role == 'institution_admin');
        })
        .toList();
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
    if (mounted) setState(() => _memberships = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة المؤسسة'),
          actions: [
            IconButton(
              tooltip: 'تحديث العضويات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _memberships = _load()),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _memberships,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final message = snapshot.error
                  .toString()
                  .replaceFirst('Exception: ', '');
              final requiresAuthentication =
                  message.contains('سجّل الدخول') || message.contains('انتهت الجلسة');
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.business_outlined, size: 44),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => setState(() => _memberships = _load()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                            if (requiresAuthentication)
                              OutlinedButton.icon(
                                onPressed: _openLogin,
                                icon: const Icon(Icons.login),
                                label: const Text('تسجيل الدخول'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.business_center_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(
                        'لا توجد عضويات إدارية لمؤسسة.',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'إذا كنت مديراً لأكاديمية، يمكنك فتح مساحة الأكاديميات بدلاً من مساحة المؤسسة.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AcademyWorkspacePage(),
                            ),
                          );
                        },
                        child: const Text('فتح مساحة الأكاديميات'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'المؤسسات التي تديرها',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final m in list)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.business_outlined),
                      title: Text(m['academyId']?.toString() ?? '—'),
                      subtitle: Text('${m['role']} • ${m['status']}'),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => AcademyToolsPage(
                              academyId: m['academyId']?.toString() ?? '',
                              role: m['role']?.toString() ?? '',
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const AcademyWorkspacePage()),
                    );
                  },
                  child: const Text('فتح مساحة الأكاديميات'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
