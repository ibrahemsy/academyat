import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import 'auth_page.dart';
import 'change_password_page.dart';
import '../institution/institution_workspace_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({this.loadProfile, super.key});

  /// Optional source for deterministic previews and widget tests.
  final Future<Map<String, dynamic>?> Function()? loadProfile;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _auth = AuthService();
  late Future<Map<String, dynamic>?> _profile;

  @override
  void initState() {
    super.initState();
    _profile = _load();
  }

  Future<Map<String, dynamic>?> _load() {
    return widget.loadProfile?.call() ?? _loadFromApi();
  }

  Future<Map<String, dynamic>?> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null) return null;
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/auth/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      final refreshed = await _auth.refreshAccessToken();
      if (!refreshed) {
        await _auth.clearToken();
        return null;
      }
      return _loadFromApi();
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الملف الشخصي (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الملف الشخصي غير صحيحة');
    return Map<String, dynamic>.from(decoded);
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
    if (mounted) setState(() => _profile = _load());
  }

  Future<void> _logout() async {
    await _auth.logout();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم تسجيل الخروج.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الملف الشخصي'),
          actions: [
            IconButton(
              tooltip: 'تحديث الملف الشخصي',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() {
                  _profile = _load();
                });
              },
            ),
          ],
        ),
        body: FutureBuilder<Map<String, dynamic>?>(
          future: _profile,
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
                        const Icon(Icons.person_off_outlined, size: 44),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                setState(() {
                  _profile = _load();
                });
              },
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
            final data = snapshot.data;
            if (data == null) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.account_circle_outlined, size: 44),
                    const SizedBox(height: 8),
                    const Text('غير مسجّل الدخول.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _openLogin,
                      child: const Text('تسجيل الدخول'),
                    ),
                  ],
                ),
              );
            }
            final email = data['email']?.toString() ?? '—';
            final name = data['displayName']?.toString() ?? data['name']?.toString() ?? '—';
            final role = data['role']?.toString() ?? data['platformRole']?.toString() ?? '—';
            final memberships = (data['memberships'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final institutions = (data['institutions'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text(name),
                    subtitle: Text(email),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('الدور على المنصة'),
                  subtitle: Text(role),
                ),
                const Divider(),
                Text('العضويات', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (memberships.isEmpty)
                  const Text('لا توجد عضويات أكاديمية.')
                else
                  ...memberships.map((m) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.school_outlined),
                          title: Text(m['academyId']?.toString() ?? '—'),
                          subtitle: Text('${m['role'] ?? ''} • ${m['status'] ?? ''}'),
                        ),
                      )),
                if (institutions.isNotEmpty) ...[
                  const Divider(height: 32),
                  Text('عضويات المؤسسات', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ...institutions.map((institution) {
                    final displayName = institution['displayName'];
                    final localizedName = displayName is Map
                        ? (displayName['ar'] ?? displayName['en'] ?? '').toString()
                        : '';
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.account_balance_outlined),
                        title: Text(localizedName.trim().isNotEmpty
                            ? localizedName
                            : institution['legalName']?.toString() ?? 'مؤسسة تعليمية'),
                        subtitle: Text('${institution['role'] ?? ''} • ${institution['institutionStatus'] ?? ''}'),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const InstitutionWorkspacePage(),
                      ),
                    ),
                    icon: const Icon(Icons.account_balance_outlined),
                    label: const Text('فتح مساحة إدارة المؤسسات'),
                  ),
                ],
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const ChangePasswordPage()),
                    );
                  },
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('تغيير كلمة المرور'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('تسجيل الخروج'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
