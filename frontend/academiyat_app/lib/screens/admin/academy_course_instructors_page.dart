import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import 'course_instructors_page.dart';

class AcademyCourseInstructorsPage extends StatefulWidget {
  const AcademyCourseInstructorsPage({
    required this.academyId,
    this.loadCourses,
    super.key,
  });

  final String academyId;
  final Future<List<Map<String, dynamic>>> Function()? loadCourses;

  @override
  State<AcademyCourseInstructorsPage> createState() =>
      _AcademyCourseInstructorsPageState();
}

class _AcademyCourseInstructorsPageState
    extends State<AcademyCourseInstructorsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _courses;

  @override
  void initState() {
    super.initState();
    _courses = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (widget.loadCourses != null) return widget.loadCourses!();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse(
        '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(widget.academyId)}/admin/catalog/courses',
      ),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دورات الأكاديمية (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['courses'] is! List) {
      throw const FormatException('صيغة فهرس الدورات غير صحيحة.');
    }
    return (decoded['courses'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((course) =>
            (course['id']?.toString() ?? course['courseId']?.toString() ?? '')
                .isNotEmpty)
        .toList(growable: false);
  }

  String _title(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) {
      return (value['ar'] ?? value['en'] ?? course['id'] ?? 'دورة').toString();
    }
    return (value ?? course['id'] ?? 'دورة').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('اختيار دورة لإدارة مدرّسيها'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: () {
                setState(() {
                  _courses = _load();
                });
              },
              icon: const Icon(Icons.refresh),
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
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 40),
                      const SizedBox(height: 12),
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () {
                setState(() {
                  _courses = _load();
                });
              },
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final courses = snapshot.data ?? [];
            if (courses.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لا توجد دورات في فهرس هذه الأكاديمية حالياً. أضف الدورة أولاً ثم عد لإسناد المدرّسين.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: courses.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final course = courses[index];
                final id = (course['id'] ?? course['courseId']).toString();
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.menu_book_outlined),
                    ),
                    title: Text(_title(course)),
                    subtitle: Text(id),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CourseInstructorsPage(
                          academyId: widget.academyId,
                          courseId: id,
                          courseTitle: _title(course),
                        ),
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
