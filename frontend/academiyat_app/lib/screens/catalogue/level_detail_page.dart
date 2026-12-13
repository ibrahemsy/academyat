import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../../services/media_service.dart';
import '../instructor/content_editor_page.dart';
import '../instructor/visual_level_editor_page.dart';
import 'assessment_page.dart';
import 'live_sessions_page.dart';
import 'pdf_viewer_page.dart';
import 'video_player_page.dart';

class LevelDetailPage extends StatefulWidget {
  const LevelDetailPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.enrollmentId,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final String? enrollmentId;

  @override
  State<LevelDetailPage> createState() => _LevelDetailPageState();
}

class _LevelDetailPageState extends State<LevelDetailPage> {
  final _auth = AuthService();
  final _media = MediaService();
  late Future<Map<String, dynamic>> _levelFuture;

  @override
  void initState() {
    super.initState();
    _levelFuture = _loadLevel();
  }

  Future<Map<String, dynamic>> _loadLevel() async {
    final token = await _auth.ensureAccessToken();
    final headers = <String, String>{};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(widget.academyId)}'
      '/courses/${Uri.encodeComponent(widget.courseId)}'
      '/levels/${Uri.encodeComponent(widget.levelId)}',
    );
    final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      if (widget.enrollmentId != null && token != null) {
        final learnUri = Uri.parse(
          '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(widget.enrollmentId!)}'
          '/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}',
        );
        final learnResp = await http
            .get(learnUri, headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 15));
        if (learnResp.statusCode == 200) {
          final decoded = jsonDecode(utf8.decode(learnResp.bodyBytes));
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
        }
      }
      throw Exception('تعذر تحميل المستوى (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة المستوى غير صحيحة');
    return Map<String, dynamic>.from(decoded);
  }

  String _titleOf(dynamic title, String fallback) {
    if (title is Map) return (title['ar'] ?? title['en'] ?? fallback).toString();
    return (title ?? fallback).toString();
  }

  bool _looksLikePdf(String? url, String? type, String? mediaId) {
    final t = (type ?? '').toLowerCase();
    if (t.contains('pdf')) return true;
    final u = (url ?? '').toLowerCase();
    if (u.endsWith('.pdf') || u.contains('application/pdf')) return true;
    final m = (mediaId ?? '').toLowerCase();
    return m.endsWith('.pdf');
  }

  Future<void> _markLessonComplete(String lessonId) async {
    final enrollmentId = widget.enrollmentId;
    final token = await _auth.ensureAccessToken();
    if (!mounted) return;
    if (enrollmentId == null || token == null || lessonId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب أن تكون مسجلاً في الدورة لتسجيل التقدم.')),
      );
      return;
    }
    try {
      final response = await http.put(
        Uri.parse(
          '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(enrollmentId)}/progress',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': widget.levelId,
          'lessonId': lessonId,
          'state': 'completed',
          'progressPercent': 100,
          'lastPositionSeconds': 0,
        }),
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            response.statusCode == 200 || response.statusCode == 204
                ? 'تم تسجيل إكمال الدرس.'
                : 'تعذر تسجيل التقدم (HTTP ${response.statusCode})',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _openLesson(Map<String, dynamic> lesson) async {
    final title = _titleOf(lesson['title'], lesson['id']?.toString() ?? 'درس');
    final media = lesson['media'] is Map
        ? Map<String, dynamic>.from(lesson['media'] as Map)
        : <String, dynamic>{};
    final videoAssets = (media['videos'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final pdfAssets = (media['pdfs'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final nestedVideoId = videoAssets.isEmpty
        ? null
        : videoAssets.first['assetId']?.toString();
    final nestedPdfId = pdfAssets.isEmpty
        ? null
        : pdfAssets.first['assetId']?.toString();
    final mediaId = lesson['mediaId']?.toString() ??
        lesson['videoMediaId']?.toString() ??
        lesson['pdfMediaId']?.toString() ??
        (media['id']?.toString()) ??
        nestedVideoId ??
        nestedPdfId;
    final contentType = lesson['contentType']?.toString() ??
        lesson['mediaType']?.toString() ??
        (nestedPdfId != null && mediaId == nestedPdfId ? 'application/pdf' : null) ??
        (media['contentType']?.toString());
    final directUrl = lesson['streamUrl']?.toString() ??
        lesson['videoUrl']?.toString() ??
        lesson['pdfUrl']?.toString() ??
        lesson['fileUrl']?.toString();

    if (_looksLikePdf(directUrl, contentType, mediaId)) {
      var url = directUrl;
      if ((url == null || url.isEmpty) && mediaId != null && mediaId.isNotEmpty) {
        try {
          url = (await _media.resolveStreamAccess(mediaId)).streamUrl;
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
            );
          }
          return;
        }
      }
      if (url == null || url.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('لا يوجد ملف PDF مرتبط بهذا الدرس.')),
          );
        }
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PdfViewerPage(title: title, pdfUrl: url!),
        ),
      );
      return;
    }

    if (mediaId != null && mediaId.isNotEmpty) {
      try {
        final access = await _media.resolveStreamAccess(mediaId);
        if (!mounted) return;
        await openLessonVideo(
          context,
          title: title,
          streamUrl: access.streamUrl,
          accessToken: access.mediaAccessToken,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
          );
        }
      }
      return;
    }
    if (directUrl != null && directUrl.isNotEmpty) {
      await openLessonVideo(context, title: title, streamUrl: directUrl);
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد وسائط مرتبطة بهذا الدرس.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('مستوى ${widget.levelId}'),
          actions: [
            IconButton(
              tooltip: 'محرر مرئي',
              icon: const Icon(Icons.dashboard_customize_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => VisualLevelEditorPage(
                      academyId: widget.academyId,
                      courseId: widget.courseId,
                      levelId: widget.levelId,
                    ),
                  ),
                );
              },
            ),
            IconButton(
              tooltip: 'محرر JSON',
              icon: const Icon(Icons.data_object),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ContentEditorPage(
                      academyId: widget.academyId,
                      courseId: widget.courseId,
                      levelId: widget.levelId,
                    ),
                  ),
                );
              },
            ),
            IconButton(
              tooltip: 'جلسات مباشرة',
              icon: const Icon(Icons.video_call_outlined),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LiveSessionsPage(
                      academyId: widget.academyId,
                      courseId: widget.courseId,
                      levelId: widget.levelId,
                      enrollmentId: widget.enrollmentId,
                    ),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _levelFuture = _loadLevel()),
            ),
          ],
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _levelFuture,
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
                        onPressed: () => setState(() => _levelFuture = _loadLevel()),
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final level = snapshot.data!;
            final levelTitle = _titleOf(level['title'], widget.levelId);
            final units = (level['units'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final assessments = (level['assessments'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(levelTitle, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('${widget.academyId} / ${widget.courseId} / ${widget.levelId}'),
                const SizedBox(height: 16),
                if (units.isEmpty)
                  const Text('لا توجد وحدات في هذا المستوى بعد.')
                else
                  for (final unit in units) ...[
                    Card(
                      child: ExpansionTile(
                        title: Text(_titleOf(unit['title'], unit['id']?.toString() ?? 'وحدة')),
                        subtitle: Text(unit['id']?.toString() ?? ''),
                        children: [
                          for (final lesson in (unit['lessons'] as List? ?? const [])
                              .whereType<Map>()
                              .map((e) => Map<String, dynamic>.from(e)))
                            ListTile(
                              leading: const Icon(Icons.play_circle_outline),
                              title: Text(_titleOf(lesson['title'], lesson['id']?.toString() ?? 'درس')),
                              subtitle: Text(lesson['id']?.toString() ?? ''),
                              onTap: () => _openLesson(lesson),
                              trailing: widget.enrollmentId != null
                                  ? IconButton(
                                      tooltip: 'إكمال الدرس',
                                      icon: const Icon(Icons.check_circle_outline),
                                      onPressed: () => _markLessonComplete(lesson['id']?.toString() ?? ''),
                                    )
                                  : null,
                            ),
                        ],
                      ),
                    ),
                  ],
                if (assessments.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  Text('الاختبارات', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  for (final a in assessments)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_titleOf(a['title'], a['id']?.toString() ?? 'اختبار')),
                        subtitle: Text(a['id']?.toString() ?? ''),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AssessmentPage(
                                academyId: widget.academyId,
                                courseId: widget.courseId,
                                assessmentId: a['id']?.toString() ?? '',
                                enrollmentId: widget.enrollmentId,
                                levelId: widget.levelId,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
