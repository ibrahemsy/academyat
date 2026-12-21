import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../core/course_locale_profile.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import '../admin/create_level_page.dart';
import '../catalogue/course_detail_page.dart';
import '../catalogue/course_levels_page.dart';
import 'student_progress_page.dart';
import 'educator_credentials_page.dart';
import 'educator_affiliations_page.dart';

typedef InstructorCoursesLoader = Future<List<Map<String, dynamic>>> Function();

/// Collects academy-admin capabilities independently of membership ordering.
List<String> activeInstructorWorkspaceAcademyIds(
  Iterable<Map<String, dynamic>> memberships,
) =>
    memberships
        .where((membership) =>
            membership['status'] == 'active' &&
            (membership['role'] == 'instructor' ||
                membership['role'] == 'academy_admin'))
        .map((membership) => membership['academyId']?.toString().trim() ?? '')
        .where((academyId) => academyId.isNotEmpty)
        .toSet()
        .toList();

Set<String> activeInstructorWorkspaceAcademyAdminIds(
  Iterable<Map<String, dynamic>> memberships,
) =>
    memberships
        .where((membership) =>
            membership['status'] == 'active' &&
            membership['role'] == 'academy_admin')
        .map((membership) => membership['academyId']?.toString().trim() ?? '')
        .where((academyId) => academyId.isNotEmpty)
        .toSet();

class InstructorWorkspacePage extends StatefulWidget {
  const InstructorWorkspacePage({this.loadCourses, super.key});

  final InstructorCoursesLoader? loadCourses;

  @override
  State<InstructorWorkspacePage> createState() => _InstructorWorkspacePageState();
}

class _InstructorWorkspacePageState extends State<InstructorWorkspacePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _courses;

  @override
  void initState() {
    super.initState();
    _courses = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final injectedLoader = widget.loadCourses;
    if (injectedLoader != null) return injectedLoader();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً.');
    }

    // The API exposes the current user's memberships and a permission-filtered
    // academy catalogue. There is no global /instructor/courses endpoint.
    final profileResponse = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/auth/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    if (profileResponse.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة.');
    }
    if (profileResponse.statusCode != 200) {
      throw Exception('تعذر تحميل عضويات المدرّس (HTTP ${profileResponse.statusCode})');
    }

    final profile = jsonDecode(utf8.decode(profileResponse.bodyBytes));
    if (profile is! Map || profile['memberships'] is! List) {
      throw const FormatException('بيانات عضويات الحساب غير صحيحة.');
    }

    final memberships = (profile['memberships'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) {
          final role = item['role']?.toString();
          return item['status'] == 'active' &&
              (role == 'instructor' || role == 'academy_admin');
        })
        .toList();

    final academyAdminIds = activeInstructorWorkspaceAcademyAdminIds(memberships);
    final courses = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final academyId in activeInstructorWorkspaceAcademyIds(memberships)) {

      final response = await http.get(
        Uri.parse(
          '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(academyId)}/admin/catalog/courses',
        ),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }
      // An academy may not have a seeded catalogue yet; do not hide other
      // academies' courses because of that one missing catalogue.
      if (response.statusCode == 404) continue;
      if (response.statusCode != 200) {
        throw Exception(
          'تعذر تحميل دورات أكاديمية $academyId (HTTP ${response.statusCode})',
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['courses'] is! List) {
        throw FormatException('صيغة فهرس دورات الأكاديمية $academyId غير صحيحة.');
      }
      for (final item in decoded['courses'] as List) {
        if (item is! Map) continue;
        final course = Map<String, dynamic>.from(item);
        course['academyId'] ??= academyId;
        course['canCreateLevel'] = academyAdminIds.contains(academyId);
        final courseId = course['id']?.toString() ?? '';
        if (courseId.isEmpty) continue;
        final key = '$academyId/$courseId';
        if (seen.add(key)) courses.add(course);
      }
    }

    return courses;
  }

  Future<void> _openCourseTools(
    String academyId,
    String courseId,
    String title,
    Map<String, dynamic> course,
  ) async {
    final selectedAction = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(title), subtitle: Text('$academyId / $courseId')),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.list_alt),
                title: const Text('المستويات والدروس'),
                onTap: () => Navigator.pop(ctx, 'levels'),
              ),
              if (course['canCreateLevel'] == true)
                ListTile(
                  leading: const Icon(Icons.add_box_outlined),
                  title: const Text('إنشاء مستوى'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => CreateLevelPage(
                        academyId: academyId,
                        courseId: courseId,
                      ),
                    ));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.insights_outlined),
                title: const Text('تقدم الطلاب'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => StudentProgressPage(
                      academyId: academyId,
                      courseId: courseId,
                      courseTitle: title,
                      academyAdminAccess: course['canCreateLevel'] == true,
                    ),
                  ));
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('عرض كطالب'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => CourseDetailPage(
                      academyId: academyId,
                      courseId: courseId,
                      courseSummary: course,
                    ),
                  ));
                },
              ),
            ],
          ),
        ),
      ),
    );

    // Wait for the bottom-sheet route to finish closing before pushing the
    // selected destination. This avoids competing route transitions on the
    // same Navigator and guarantees the destination becomes active.
    if (!mounted || selectedAction != 'levels') return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CourseLevelsPage(
        academyId: academyId,
        courseId: courseId,
        courseTitle: title,
        locales: courseVisibleLocales(course),
        canEdit: true,
        canCreateLevel: course['canCreateLevel'] == true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة المدرّس'),
          actions: [
            IconButton(
              tooltip: 'اعتمادات المدرّس',
              icon: const Icon(Icons.workspace_premium_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const EducatorCredentialsPage()),
              ),
            ),
            IconButton(
              tooltip: 'الانتساب إلى الأكاديميات',
              icon: const Icon(Icons.account_balance_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const EducatorAffiliationsPage()),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() {
                  _courses = _load();
                });
              },
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final message = snapshot.error.toString().replaceFirst('Exception: ', '');
              final needsLogin = message.contains('سجّل الدخول') ||
                  message.contains('انتهت الجلسة');
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 40),
                      const SizedBox(height: 12),
                      Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                setState(() {
                  _courses = _load();
                });
              },
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                          if (needsLogin)
                            FilledButton(
                              onPressed: () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                                );
                                if (mounted) setState(() => _courses = _load());
                              },
                              child: const Text('تسجيل الدخول'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }
            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لا توجد دورات مسندة إليك حالياً.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.builder(
              padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
              itemCount: list.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 18),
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
                                'مساحة إدارة المحتوى التعليمي',
                                style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'تابع الدورات المسندة إليك، وأدر المستويات والدروس وتقدم المتعلمين.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.cast_for_education_rounded, color: Colors.white, size: 42),
                      ],
                    ),
                  );
                }
                if (i == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE5EAF1)),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.menu_book_outlined, color: Color(0xFF2457A7)),
                              const SizedBox(width: 10),
                              Text(
                                '${list.length} دورة مسندة',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final c = list[i - 2];
                final academyId = c['academyId']?.toString() ?? '';
                final courseId = c['id']?.toString() ?? c['courseId']?.toString() ?? '';
                final title = localizedCourseValue(
                  c['title'],
                  courseVisibleLocales(c),
                  fallback: courseId,
                );
                return Card(
                  elevation: 0,
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFE5EAF1)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openCourseTools(academyId, courseId, title.toString(), c),
                    child: Padding(
                      padding: const EdgeInsets.all(15),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF1FB),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.edit_note_rounded, color: Color(0xFF2457A7), size: 27),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title.toString(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 5),
                                Text(
                                  'الأكاديمية: $academyId • الدورة: $courseId',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF718096)),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: Color(0xFF7B899B)),
                        ],
                      ),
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
