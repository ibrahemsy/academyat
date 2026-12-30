import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import 'memberships_page.dart';
import 'payment_orders_page.dart';
import 'academy_courses_page.dart';
import 'academy_course_instructors_page.dart';
import 'academy_learners_page.dart';
import 'content_migration_page.dart';

typedef AcademyMembershipsLoader = Future<List<Map<String, dynamic>>> Function();

class AcademyWorkspacePage extends StatefulWidget {
  const AcademyWorkspacePage({super.key, this.loadMemberships});

  final AcademyMembershipsLoader? loadMemberships;

  @override
  State<AcademyWorkspacePage> createState() => _AcademyWorkspacePageState();
}

class _AcademyWorkspacePageState extends State<AcademyWorkspacePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _memberships;

  @override
  void initState() {
    super.initState();
    _memberships = _load();
  }

  Future<List<Map<String, dynamic>>> _load() =>
      widget.loadMemberships?.call() ?? _loadFromApi();

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً.');
    }
    if (!mounted) return <Map<String, dynamic>>[];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/auth/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل العضويات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['memberships'] is! List) {
      throw const FormatException('صيغة عضويات الحساب غير صحيحة');
    }
    return (decoded['memberships'] as List)
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((m) => m['status'] == 'active')
        .where((m) => m['academyId']?.toString().trim().isNotEmpty == true)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة عمل الأكاديميات'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() { _memberships = _load(); }),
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
              final msg = snapshot.error.toString().replaceFirst('Exception: ', '');
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(msg),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                        );
                        if (mounted) setState(() { _memberships = _load(); });
                      },
                      child: const Text('تسجيل الدخول'),
                    ),
                  ],
                ),
              );
            }
            final list = (snapshot.data ?? [])
                .where((membership) =>
                    membership['status'] == 'active' &&
                    membership['academyId']?.toString().trim().isNotEmpty == true)
                .toList(growable: false);
            if (list.isEmpty) {
              return const Center(child: Text('لا توجد عضويات أكاديمية نشطة.'));
            }
            return ListView(
              padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.all(21),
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
                              'أكاديمياتك ومساحات إدارتك',
                              style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              'اختر الأكاديمية لإدارة البرامج والدورات والطلاب والعمليات المسموح بها حسب دورك.',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.apartment_rounded, color: Colors.white, size: 40),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('الأكاديميات النشطة (${list.length})', style: Theme.of(context).textTheme.titleLarge),
                ),
                for (final m in list)
                  Card(
                    elevation: 0,
                    color: Colors.white,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: Color(0xFFE5EAF1)),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFEAF1FB),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(Icons.apartment_outlined, color: Color(0xFF2457A7)),
                      ),
                      title: Text(m['academyId']?.toString() ?? '—', style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text('${m['role'] ?? ''} • ${m['status'] ?? ''}'),
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: m['status'] != 'active'
                          ? null
                          : () {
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
              ],
            );
          },
        ),
      ),
    );
  }
}

class AcademyToolsPage extends StatelessWidget {
  const AcademyToolsPage({
    required this.academyId,
    required this.role,
    super.key,
  });

  final String academyId;
  final String role;

  @override
  Widget build(BuildContext context) {
    // The persisted academy-membership contract currently grants academy
    // management to academy_admin only. Institution roles and generic labels
    // must not be promoted to academy permissions in the Flutter UI.
    final canManage = role == 'academy_admin';

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('أدوات الأكاديمية — $academyId')),
        body: ListView(
          padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(21),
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
                          'إدارة الأكاديمية',
                          style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'الوصول إلى الأدوات يعتمد على صلاحية عضويتك في الأكاديمية.',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.tune_rounded, color: Colors.white, size: 40),
                ],
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.badge_outlined, color: Color(0xFF2457A7)),
                title: Text('الدور: $role'),
                subtitle: Text('الأكاديمية: $academyId'),
              ),
            ),
            const SizedBox(height: 12),
            if (!canManage)
              const Card(
                elevation: 0,
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, color: Color(0xFF2457A7)),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'لا تتوفر أدوات إدارة لهذه العضوية. يمكنك التواصل مع مدير الأكاديمية لتحديد الصلاحيات المناسبة.',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (canManage) ...[
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.payments_outlined),
                  title: const Text('مراجعة طلبات الدفع'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AcademyPaymentOrdersPage(academyId: academyId),
                      ),
                    );
                  },
                ),
              ),
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.school_outlined),
                  title: const Text('إسناد المدرّسين إلى الدورات'),
                  subtitle: const Text('اختر دورة ثم أضف المدرّسين أو ألغِ إسنادهم'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AcademyCourseInstructorsPage(
                          academyId: academyId,
                        ),
                      ),
                    );
                  },
                ),
              ),
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: const Text('البرامج والدورات والمستويات'),
                  subtitle: const Text('إنشاء البرامج وإدارة المستويات والدروس والاختبارات'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => AcademyCoursesPage(academyId: academyId),
                    ));
                  },
                ),
              ),
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.sync_alt_outlined),
                  title: const Text('فحص وترحيل محتوى المناهج'),
                  subtitle: const Text('مقارنة ملفات JSON مع PostgreSQL وتشغيل تجربة جافة قبل الترحيل'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => ContentMigrationPage(academyId: academyId),
                    ));
                  },
                ),
              ),
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.groups_2_outlined),
                  title: const Text('طلاب الأكاديمية وتقدمهم'),
                  subtitle: const Text('المسجلون في الدورات ونسب الإنجاز ونتائج الاختبارات والشهادات'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => AcademyLearnersPage(academyId: academyId),
                    ));
                  },
                ),
              ),
              Card(
                elevation: 0,
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                ),
                child: ListTile(
                  leading: const Icon(Icons.group_outlined),
                  title: const Text('الأعضاء والعضويات'),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AcademyMembershipsPage(academyId: academyId),
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
