import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import 'level_detail_page.dart';
import '../instructor/visual_level_editor_page.dart';

class CourseLevelsPage extends StatefulWidget {
  const CourseLevelsPage({
    required this.academyId,
    required this.courseId,
    this.enrollmentId,
    this.courseTitle,
    this.canEdit = false,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String? enrollmentId;
  final String? courseTitle;
  final bool canEdit;

  @override
  State<CourseLevelsPage> createState() => _CourseLevelsPageState();
}

class _CourseLevelsPageState extends State<CourseLevelsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _levelsFuture;

  @override
  void initState() {
    super.initState();
    _levelsFuture = _loadLevels();
  }

  Future<List<Map<String, dynamic>>> _loadLevels() async {
    final token = await _auth.ensureAccessToken();
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/catalog/academies/${Uri.encodeComponent(widget.academyId)}'
      '/courses/${Uri.encodeComponent(widget.courseId)}',
    );
    final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل محتوى الدورة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة الدورة غير صحيحة');
    final levels = (decoded['levels'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return levels;
  }

  String _titleOf(dynamic title, String fallback) {
    if (title is Map) return (title['ar'] ?? title['en'] ?? fallback).toString();
    return (title ?? fallback).toString();
  }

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
              onPressed: () => setState(() => _levelsFuture = _loadLevels()),
            ),
          ],
        ),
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
                      onPressed: () => setState(() => _levelsFuture = _loadLevels()),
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
              padding: const EdgeInsets.all(16),
              itemCount: levels.length,
              itemBuilder: (context, i) {
                final level = levels[i];
                final levelId = level['id']?.toString() ?? '';
                final title = _titleOf(level['title'], levelId);
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(title),
                    subtitle: Text(levelId),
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
                        : const Icon(Icons.chevron_left),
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
