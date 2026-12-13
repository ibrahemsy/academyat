import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import '../admin/create_level_page.dart';
import '../catalogue/course_detail_page.dart';
import '../catalogue/course_levels_page.dart';
import 'student_progress_page.dart';

class InstructorWorkspacePage extends StatefulWidget {
  const InstructorWorkspacePage({super.key});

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
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('سجّل الدخول أولاً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/instructor/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة.');
    }
    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دورات المدرّس (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is List) {
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (decoded is Map && decoded['courses'] is List) {
      return (decoded['courses'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  void _openCourseTools(String academyId, String courseId, String title, Map<String, dynamic> course) {
    showModalBottomSheet<void>(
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
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => CourseLevelsPage(
                      academyId: academyId,
                      courseId: courseId,
                      courseTitle: title,
                    ),
                  ));
                },
              ),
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
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _courses = _load()),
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
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                    FilledButton(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                        );
                        setState(() => _courses = _load());
                      },
                      child: const Text('تسجيل الدخول'),
                    ),
                  ],
                ),
              );
            }
            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لا توجد دورات مسندة إليك حالياً، أو أن واجهة المدرّس على الخادم لم تُفعّل بعد.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final c = list[i];
                final academyId = c['academyId']?.toString() ?? '';
                final courseId = c['id']?.toString() ?? c['courseId']?.toString() ?? '';
                final title = c['title'] is Map
                    ? (c['title']['ar'] ?? c['title']['en'] ?? courseId)
                    : (c['title'] ?? courseId);
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.edit_note),
                    title: Text(title.toString()),
                    subtitle: Text('$academyId / $courseId'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => _openCourseTools(academyId, courseId, title.toString(), c),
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
