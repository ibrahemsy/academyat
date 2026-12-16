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
    final memberships = (decoded['memberships'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((m) => m['status'] == 'active' && m['role'] == 'academy_admin')
        .toList();

    // /auth/me returns academy IDs. Resolve readable names from the public
    // academy catalogue; keep IDs as a fallback if that catalogue is offline.
    try {
      final catalogueResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/catalog/academies'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (catalogueResponse.statusCode == 200) {
        final catalogue = jsonDecode(utf8.decode(catalogueResponse.bodyBytes));
        if (catalogue is List) {
          final names = <String, String>{};
          for (final item in catalogue.whereType<Map>()) {
            final id = item['id']?.toString() ?? '';
            final displayName = item['displayName'];
            final name = displayName is Map
                ? (displayName['ar'] ?? displayName['en'] ?? '').toString()
                : displayName is String
                    ? displayName
                    : '';
            if (id.isNotEmpty && name.trim().isNotEmpty) {
              names[id] = name.trim();
            }
          }
          for (final membership in memberships) {
            final id = membership['academyId']?.toString() ?? '';
            membership['academyName'] = names[id] ?? id;
          }
        }
      }
    } catch (_) {
      // The workspace remains usable with the academy ID fallback.
    }
    return memberships;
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
          title: const Text('مساحة إدارة الأكاديميات'),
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
                        'لا توجد عضويات إدارة أكاديمية لهذا الحساب.',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'ستظهر هنا الأكاديميات التي تملك فيها صلاحية الإدارة.',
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
                  'الأكاديميات التي تديرها',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final m in list)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.business_outlined),
                      title: Text(
                        m['academyName']?.toString().trim().isNotEmpty == true
                            ? m['academyName'].toString()
                            : m['academyId']?.toString() ?? '—',
                      ),
                      subtitle: Text('${m['academyId']} • ${m['role']} • ${m['status']}'),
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
