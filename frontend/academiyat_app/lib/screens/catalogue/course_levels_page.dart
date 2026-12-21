import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../core/course_locale_profile.dart';
import '../../services/auth_service.dart';
import 'level_detail_page.dart';
import '../instructor/visual_level_editor_page.dart';
import '../admin/create_level_page.dart';

typedef CourseLevelsLoader = Future<List<Map<String, dynamic>>> Function();

class CourseLevelsPage extends StatefulWidget {
  const CourseLevelsPage({
    required this.academyId,
    required this.courseId,
    this.enrollmentId,
    this.courseTitle,
    this.locales = const ['ar', 'tr', 'en'],
    this.canEdit = false,
    this.canCreateLevel = true,
    this.loadLevels,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String? enrollmentId;
  final String? courseTitle;
  final List<String> locales;
  final bool canEdit;
  final bool canCreateLevel;
  final CourseLevelsLoader? loadLevels;

  @override
  State<CourseLevelsPage> createState() => _CourseLevelsPageState();
}

class _CourseLevelsPageState extends State<CourseLevelsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _levelsFuture;

  @override
  void initState() {
    super.initState();
    _levelsFuture = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final levels = await (widget.loadLevels?.call() ?? _loadLevels());
    // Keep injected loaders and the live API on the same curriculum ordering.
    levels.sort((a, b) {
      final left = a['order'] is num ? (a['order'] as num).toInt() : 0;
      final right = b['order'] is num ? (b['order'] as num).toInt() : 0;
      return left.compareTo(right);
    });
    return levels;
  }

  Future<List<Map<String, dynamic>>> _loadLevels() async {
    final token = await _auth.ensureAccessToken();
    if (widget.canEdit && (token == null || token.isEmpty)) {
      throw Exception('سجّل الدخول بصلاحية تحرير المحتوى.');
    }
    final base = widget.canEdit
        ? '$apiBaseUrl/api/v1/admin/academies/'
        : '$apiBaseUrl/api/v1/academies/';
    final uri = Uri.parse(base + Uri.encodeComponent(widget.academyId) +
        '/courses/' + Uri.encodeComponent(widget.courseId));
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) headers['Authorization'] = 'Bearer $token';
    final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('لا تملك صلاحية الوصول إلى هذه الدورة.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل محتوى الدورة (HTTP ' + response.statusCode.toString() + ').');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الدورة غير صحيحة.');
    final references = decoded['levelRefs'] is List
        ? decoded['levelRefs'] as List
        : decoded['levels'] is List
            ? decoded['levels'] as List
            : const <dynamic>[];
    final levels = references.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList()
      ..sort((a, b) {
        final left = a['order'] is num ? (a['order'] as num).toInt() : 0;
        final right = b['order'] is num ? (b['order'] as num).toInt() : 0;
        return left.compareTo(right);
      });
    return levels;
  }

  String _titleOf(dynamic title, String fallback) => localizedCourseValue(
        title,
        widget.locales,
        fallback: fallback,
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.courseTitle ?? widget.courseId),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() {
                  _levelsFuture = _load();
                });
              },
            ),
          ],
        ),
        floatingActionButton: widget.canEdit && widget.canCreateLevel
            ? FloatingActionButton.extended(
                onPressed: () async {
                  final created = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => CreateLevelPage(
                        academyId: widget.academyId,
                        courseId: widget.courseId,
                      ),
                    ),
                  );
                  if (created == true && mounted) {
                    setState(() => _levelsFuture = _load());
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('إضافة مستوى'),
              )
            : null,
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _levelsFuture,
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
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                setState(() {
                  _levelsFuture = _load();
                });
              },
                      child: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }
            final levels = snapshot.data ?? [];
            if (levels.isEmpty) {
              return const Center(child: Text('لا توجد مستويات منشورة لهذه الدورة.'));
            }
            return ListView.builder(
              padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
              itemCount: levels.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Container(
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
                                'محتوى الدورة ومستوياتها',
                                style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'انتقل بين المستويات للوصول إلى الدروس والمواد والأنشطة التعليمية.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.layers_rounded, color: Colors.white, size: 40),
                      ],
                    ),
                  );
                }
                if (i == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'المستويات المنشورة (${levels.length})',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  );
                }
                final level = levels[i - 2];
                final levelId = level['id']?.toString() ?? '';
                final title = _titleOf(level['title'], levelId);
                return Card(
                  elevation: 0,
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFE5EAF1)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    leading: Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF1FB),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Text(
                        '${i - 1}',
                        style: const TextStyle(color: Color(0xFF2457A7), fontWeight: FontWeight.w800),
                      ),
                    ),
                    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(levelId),
                    ),
                    trailing: widget.canEdit
                        ? PopupMenuButton<String>(
                            tooltip: 'إجراءات المستوى',
                            onSelected: (action) {
                              if (action == 'edit') {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => VisualLevelEditorPage(
                                      academyId: widget.academyId,
                                      courseId: widget.courseId,
                                      levelId: levelId,
                                      canManageLiveSessions: widget.canCreateLevel,
                                      locales: widget.locales,
                                    ),
                                  ),
                                );
                              } else if (action == 'view') {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => LevelDetailPage(
                                      academyId: widget.academyId,
                                      courseId: widget.courseId,
                                      levelId: levelId,
                                      enrollmentId: widget.enrollmentId,
                                      locales: widget.locales,
                                    ),
                                  ),
                                );
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('تحرير المحتوى')),
                              PopupMenuItem(value: 'view', child: Text('معاينة المستوى')),
                            ],
                          )
                        : const Icon(Icons.chevron_left_rounded),
                    onTap: widget.canEdit
                        ? null
                        : () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => LevelDetailPage(
                                  academyId: widget.academyId,
                                  courseId: widget.courseId,
                                  levelId: levelId,
                                  enrollmentId: widget.enrollmentId,
                                  locales: widget.locales,
                                ),
                              ),
                            );
                          },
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
