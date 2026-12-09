import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

const _learnerStorage = FlutterSecureStorage();

class LearnerCoursePage extends StatefulWidget {
  const LearnerCoursePage({
    required this.apiBaseUrl,
    required this.academyId,
    required this.courseId,
    required this.enrollmentId,
    super.key,
  });

  final String apiBaseUrl;
  final String academyId;
  final String courseId;
  final String enrollmentId;

  @override
  State<LearnerCoursePage> createState() => _LearnerCoursePageState();
}

class _LearnerCoursePageState extends State<LearnerCoursePage> {
  late Future<Map<String, dynamic>> _course;
  final Map<String, Future<Map<String, dynamic>>> _levels = {};
  final Map<String, Future<Map<String, dynamic>>> _progresses = {};
  final Map<String, Future<Map<String, int>>> _levelSummaries = {};
  final Set<String> _saving = {};

  @override
  void initState() {
    super.initState();
    _course = _getJson('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}');
  }

  Future<String> _token() async {
    final token = await _learnerStorage.read(key: 'access_token');
    if (token == null || token.trim().isEmpty) {
      throw Exception('انتهت جلسة الدخول. يرجى تسجيل الدخول مجدداً.');
    }
    return token;
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    final response = await http.get(Uri.parse('${widget.apiBaseUrl}$path'),
      headers: {'Authorization': 'Bearer ${await _token()}'}).timeout(const Duration(seconds: 20));
    if (response.bodyBytes.isEmpty) {
      throw Exception('استجابة الخادم فارغة (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200 || decoded is! Map) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحميل المحتوى' : 'استجابة غير صحيحة');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<Map<String, dynamic>> _loadLevel(String levelId) =>
      _levels.putIfAbsent(levelId, () => _getJson('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}/levels/${Uri.encodeComponent(levelId)}'));

  String _text(dynamic value) {
    if (value is Map) return (value['ar'] ?? value['en'] ?? '').toString();
    return value?.toString() ?? '';
  }

  Future<Map<String, dynamic>> _progress(String levelId, String lessonId) async {
    final path = '/api/v1/learning/enrollments/${widget.enrollmentId}/progress'
        '?academyId=${Uri.encodeQueryComponent(widget.academyId)}'
        '&courseId=${Uri.encodeQueryComponent(widget.courseId)}'
        '&levelId=${Uri.encodeQueryComponent(levelId)}'
        '&lessonId=${Uri.encodeQueryComponent(lessonId)}';
    return _getJson(path);
  }

  Future<Map<String, dynamic>> _loadProgress(String levelId, String lessonId) =>
      _progresses.putIfAbsent('$levelId/$lessonId', () => _progress(levelId, lessonId));

  Future<Map<String, int>> _loadLevelSummary(
      String levelId, List<Map<String, dynamic>> lessons) =>
      _levelSummaries.putIfAbsent(levelId, () async {
        final records = await Future.wait(lessons.map((lesson) =>
            _loadProgress(levelId, lesson['id'].toString())));
        final completed = records.where((record) => record['state'] == 'completed').length;
        final inProgress = records.where((record) => record['state'] == 'in_progress').length;
        final percent = records.isEmpty ? 0 : (records.fold<int>(0,
            (sum, record) => sum + ((record['progressPercent'] as num?)?.toInt() ?? 0)) / records.length).round();
        return {'total': records.length, 'completed': completed,
          'inProgress': inProgress, 'percent': percent};
      });

  Future<void> _saveProgress(String levelId, String lessonId, {required String state, required int percent, int? lastPositionSeconds, bool showFeedback = true, bool refreshLevel = true}) async {
    final key = '$levelId/$lessonId';
    if (_saving.contains(key)) return;
    setState(() => _saving.add(key));
    try {
      final previous = lastPositionSeconds == null
          ? await _progress(levelId!, lessonId!)
          : const <String, dynamic>{};
      final savedPosition = lastPositionSeconds ??
          (previous['lastPositionSeconds'] as num?)?.toInt() ?? 0;
      final response = await http.put(
        Uri.parse('${widget.apiBaseUrl}/api/v1/learning/enrollments/${widget.enrollmentId}/progress'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${await _token()}'},
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': levelId,
          'lessonId': lessonId,
          'state': state,
          'progressPercent': percent,
          'lastPositionSeconds': savedPosition,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(response.body);
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر حفظ تقدم الدرس');
      }
      if (mounted) {
        if (showFeedback) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(state == 'completed' ? 'تم تسجيل إكمال الدرس.' : 'تم حفظ تقدم الدرس.')));
        }
        setState(() {
          _progresses.remove(key);
          _levelSummaries.remove(levelId);
          if (refreshLevel) _levels[levelId] = _loadLevel(levelId);
        });
      }
    } catch (error) {
      if (mounted && showFeedback) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  Future<List<Map<String, dynamic>>> _assessmentAttempts(String levelId, String assessmentId) async {
    final path = '/api/v1/learning/enrollments/${widget.enrollmentId}/academies/${widget.academyId}/courses/${widget.courseId}/levels/$levelId/assessments/${Uri.encodeComponent(assessmentId)}/attempts';
    final response = await http.get(Uri.parse('${widget.apiBaseUrl}$path'),
      headers: {'Authorization': 'Bearer ${await _token()}'}).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw Exception('تعذر تحميل المحاولات (HTTP ${response.statusCode})');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map && decoded['attempts'] is List) {
      return (decoded['attempts'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  Future<void> _takeAssessment(String levelId, Map<String, dynamic> assessment) async {
    final id = assessment['id']?.toString() ?? '';
    final questions = (assessment['questions'] as List? ?? const [])
      .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    if (id.isEmpty || questions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الاختبار لا يحتوي أسئلة صالحة.')));
      return;
    }
    final answers = <String, List<String>>{};
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, refresh) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(_text(assessment['title']).isEmpty ? 'حل الاختبار' : _text(assessment['title'])),
          content: SizedBox(width: 620, child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < questions.length; index++) ...[
                Text('${index + 1}. ${_text(questions[index]['prompt'])}',
                  style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                for (final option in (questions[index]['options'] as List? ?? const []).whereType<Map>())
                  RadioListTile<String>(
                    dense: true,
                    value: option['id']?.toString() ?? '',
                    groupValue: answers[questions[index]['id']?.toString() ?? ''],
                    title: Text(_text(option['text'])),
                    onChanged: (value) => refresh(() {
                      if (value != null) answers[questions[index]['id']?.toString() ?? ''] = [value];
                    }),
                  ),
                const Divider(),
              ],
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: answers.length == questions.length ? () => Navigator.pop(dialogContext, true) : null,
              child: const Text('تسليم الإجابات')),
          ],
        ),
      )),
    );
    if (accepted != true || !mounted) return;
    try {
      final path = '/api/v1/learning/enrollments/${widget.enrollmentId}/academies/${widget.academyId}/courses/${widget.courseId}/levels/$levelId/assessments/${Uri.encodeComponent(id)}/attempts';
      final response = await http.post(Uri.parse('${widget.apiBaseUrl}$path'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${await _token()}'},
        body: jsonEncode({'answers': answers})).timeout(const Duration(seconds: 30));
      final result = response.body.isEmpty ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      if (response.statusCode != 200) throw Exception(result['code'] ?? result['title'] ?? 'تعذر تسليم الاختبار');
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('نتيجة الاختبار'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الدرجة: ${result['score'] ?? '—'} من ${result['maxScore'] ?? '—'}'),
            Text('النتيجة: ${result['passed'] == true ? 'ناجح' : 'لم تحقق درجة النجاح'}'),
            Text('درجة النجاح المطلوبة: ${result['passThresholdPercent'] ?? '—'}%'),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
        ),
      ));
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _requestCertificate() async {
    try {
      final path = '/api/v1/learning/enrollments/${widget.enrollmentId}/certificate'
        '?academyId=${Uri.encodeQueryComponent(widget.academyId)}&courseId=${Uri.encodeQueryComponent(widget.courseId)}';
      final response = await http.post(Uri.parse('${widget.apiBaseUrl}$path'),
        headers: {'Authorization': 'Bearer ${await _token()}'}).timeout(const Duration(seconds: 20));
      final data = response.body.isEmpty ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      if (response.statusCode != 200) throw Exception(data['code'] ?? data['title'] ?? 'لم تستوفِ شروط إصدار الشهادة بعد');
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('شهادة إتمام الدورة'),
          content: SelectableText('رقم الشهادة: ${data['certificateNumber'] ?? '—'}\nالحالة: ${data['status'] ?? '—'}'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
        ),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<List<Map<String, dynamic>>> _sessions(String levelId) async {
    final path = '/api/v1/learning/enrollments/${widget.enrollmentId}/academies/${widget.academyId}/courses/${widget.courseId}/levels/$levelId/live-sessions';
    final response = await http.get(Uri.parse('${widget.apiBaseUrl}$path'),
      headers: {'Authorization': 'Bearer ${await _token()}'}).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل الجلسات المباشرة (HTTP ${response.statusCode})');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) return [];
    return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Uri> _mediaStreamUri(String assetId) async {
    final response = await http.get(
      Uri.parse('${widget.apiBaseUrl}/api/v1/media/${Uri.encodeComponent(assetId)}/access'),
      headers: {'Authorization': 'Bearer ${await _token()}'},
    ).timeout(const Duration(seconds: 20));
    final data = response.body.isEmpty ? <String, dynamic>{}
      : Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
    if (response.statusCode != 200 || data['streamUrl'] == null) {
      throw Exception(data['title'] ?? data['code'] ?? 'تعذر الحصول على رابط الوسيط');
    }
    final uri = Uri.tryParse(data['streamUrl'].toString());
    if (uri == null || !uri.hasScheme) throw Exception('رابط الوسيط غير صالح');
    return uri;
  }

  Future<void> _openPdf(String assetId) async {
    try {
      final uri = await _mediaStreamUri(assetId);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) throw Exception('تعذر فتح ملف PDF');
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _playVideo(String assetId, String title, {String? levelId, String? lessonId}) async {
    VideoPlayerController? player;
    Timer? progressTimer;
    try {
      final hasLessonProgress = levelId != null && lessonId != null;
      final savedProgress = hasLessonProgress
          ? await _progress(levelId, lessonId)
          : const <String, dynamic>{};
      player = VideoPlayerController.networkUrl(await _mediaStreamUri(assetId));
      await player.initialize();
      final resumeAt = (savedProgress['lastPositionSeconds'] as num?)?.toInt() ?? 0;
      if (resumeAt > 0 && resumeAt < player.value.duration.inSeconds) {
        await player.seekTo(Duration(seconds: resumeAt));
      }
      if (!mounted) return;
      if (hasLessonProgress) {
        progressTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
          final current = player;
          if (!mounted || current == null || !current.value.isInitialized || !current.value.isPlaying) return;
          final position = current.value.position.inSeconds;
          final duration = current.value.duration.inSeconds;
          final percent = duration > 0
              ? ((position / duration) * 100).round().clamp(0, 99).toInt()
              : 0;
          await _saveProgress(levelId!, lessonId!, state: 'in_progress',
              percent: percent, lastPositionSeconds: position, showFeedback: false, refreshLevel: false);
        });
      }
      await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(title),
            content: AspectRatio(
              aspectRatio: player!.value.aspectRatio > 0 ? player.value.aspectRatio : 16 / 9,
              child: VideoPlayer(player),
            ),
            actions: [
              IconButton(
                tooltip: player!.value.isPlaying ? 'إيقاف مؤقت' : 'متابعة التشغيل',
                onPressed: () async {
                  if (player!.value.isPlaying) {
                    await player.pause();
                    if (hasLessonProgress && mounted && player.value.isInitialized) {
                      final position = player.value.position.inSeconds;
                      final duration = player.value.duration.inSeconds;
                      final percent = duration > 0
                          ? ((position / duration) * 100).round().clamp(0, 99).toInt()
                          : 0;
                      await _saveProgress(levelId!, lessonId!,
                          state: 'in_progress', percent: percent,
                          lastPositionSeconds: position, showFeedback: false, refreshLevel: false);
                    }
                  } else {
                    await player.play();
                  }
                  refreshDialog(() {});
                },
                icon: Icon(player!.value.isPlaying ? Icons.pause : Icons.play_arrow),
              ),
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
            ],
          ),
        ),
      ));
      if (mounted && player != null && player.value.isInitialized &&
          levelId != null && lessonId != null) {
        final position = player.value.position.inSeconds;
        final duration = player.value.duration.inSeconds;
        final percent = duration > 0
            ? ((position / duration) * 100).round().clamp(0, 99).toInt()
            : 0;
        await _saveProgress(levelId, lessonId,
            state: 'in_progress', percent: percent, lastPositionSeconds: position);
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر تشغيل الفيديو: $error')));
    } finally {
      progressTimer?.cancel();
      await player?.dispose();
    }
  }

  Widget _buildMedia(dynamic value, {String? levelId, String? lessonId}) {
    if (value is! Map) return const SizedBox.shrink();
    final media = Map<String, dynamic>.from(value);
    final videos = (media['videos'] as List? ?? const []).whereType<Map>().toList();
    final pdfs = (media['pdfs'] as List? ?? const []).whereType<Map>().toList();
    if (videos.isEmpty && pdfs.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final item in videos)
        ListTile(
          dense: true,
          leading: const Icon(Icons.play_circle_outline),
          title: Text(_text(item['title']).isEmpty ? 'مشاهدة الفيديو' : _text(item['title'])),
          trailing: IconButton(
            icon: const Icon(Icons.play_arrow),
            onPressed: () {
              final id = item['assetId']?.toString() ?? '';
              if (id.isNotEmpty) _playVideo(id, _text(item['title']).isEmpty ? 'مشاهدة الفيديو' : _text(item['title']), levelId: levelId, lessonId: lessonId);
            },
          ),
        ),
      for (final item in pdfs)
        ListTile(
          dense: true,
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: Text(_text(item['title']).isEmpty ? 'ملف PDF' : _text(item['title'])),
          subtitle: const Text('عرض عبر رابط محمي'),
          trailing: IconButton(
            icon: const Icon(Icons.open_in_new),
            onPressed: () {
              final id = item['assetId']?.toString() ?? '';
              if (id.isNotEmpty) _openPdf(id);
            },
          ),
        ),
    ]);
  }

  Future<void> _openLink(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر فتح الرابط.')));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('مساحة التعلم')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _course,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('تعذر تحميل الدورة: ${snapshot.error}', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _course = _getJson('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}')),
                icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ]),
          ));
          final course = snapshot.data!;
          final levels = (course['levelRefs'] as List? ?? const []).whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e)).toList();
          final title = _text(course['title']).isEmpty ? widget.courseId : _text(course['title']);
          return ListView(padding: const EdgeInsets.all(18), children: [
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(_text(course['description'])),
                const SizedBox(height: 10),
                const Chip(avatar: Icon(Icons.verified_user_outlined), label: Text('تسجيل نشط')),
              ],
            ))),
            _buildMedia(course['media']),
            const SizedBox(height: 12),
            Text('المستويات والدروس', style: Theme.of(context).textTheme.titleLarge),
            if (levels.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد مستويات منشورة لهذه الدورة بعد.'))),
            for (final level in levels)
              _buildLevelCard(level),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _requestCertificate,
              icon: const Icon(Icons.workspace_premium_outlined),
              label: const Text('طلب إصدار شهادة إتمام الدورة'),
            ),
          ]);
        },
      ),
    ),
  );

  Widget _buildLevelCard(Map<String, dynamic> levelRef) {
    final levelId = levelRef['id']?.toString() ?? '';
    if (levelId.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<Map<String, dynamic>>(
      future: _loadLevel(levelId),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Card(child: ListTile(leading: CircularProgressIndicator(), title: Text('تحميل المستوى...')));
        if (snapshot.hasError) return Card(child: ListTile(
          title: Text(_text(levelRef['title']).isEmpty ? levelId : _text(levelRef['title'])),
          subtitle: Text(snapshot.error.toString()),
          trailing: IconButton(icon: const Icon(Icons.refresh), onPressed: () => setState(() => _levels[levelId] = _loadLevel(levelId))),
        ));
        final doc = snapshot.data!;
        final units = (doc['units'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        final lessons = units.expand((unit) => (unit['lessons'] as List? ?? const [])
            .whereType<Map>().map((lesson) => Map<String, dynamic>.from(lesson)))
            .where((lesson) => (lesson['id']?.toString() ?? '').isNotEmpty).toList();
        final sessions = (doc['liveSessions'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        final assessments = (doc['assessments'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        return Card(child: ExpansionTile(
          leading: const Icon(Icons.layers_outlined),
          title: Text(_text(doc['title']).isEmpty ? levelId : _text(doc['title'])),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${units.length} وحدة • ${assessments.length} اختبار • ${sessions.length} جلسة'),
            const SizedBox(height: 5),
            FutureBuilder<Map<String, int>>(
              future: _loadLevelSummary(levelId, lessons),
              builder: (context, summarySnapshot) {
                if (summarySnapshot.hasError) return const Text('تعذر تحميل ملخص التقدم');
                if (!summarySnapshot.hasData) return const Text('جارٍ حساب تقدم المستوى...');
                final summary = summarySnapshot.data!;
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('الدروس: ${summary['completed']} مكتمل من ${summary['total']} • ${summary['inProgress']} قيد التقدم • ${summary['percent']}%'),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: summary['percent']! / 100),
                ]);
              },
            ),
          ]),
          children: [
            _buildMedia(doc['media']),
            for (final unit in units) ...[
              ListTile(title: Text(_text(unit['title']).isEmpty ? unit['id']?.toString() ?? 'وحدة' : _text(unit['title']),
                style: Theme.of(context).textTheme.titleMedium)),
              _buildMedia(unit['media']),
              for (final lesson in (unit['lessons'] as List? ?? const []).whereType<Map>())
                _buildLesson(levelId, Map<String, dynamic>.from(lesson)),
            ],
            if (assessments.isNotEmpty) ...[
              const Divider(),
              const ListTile(leading: Icon(Icons.quiz_outlined), title: Text('الاختبارات والتقييمات')),
              for (final assessment in assessments)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.assignment_outlined),
                    title: Text(_text(assessment['title']).isEmpty ? assessment['id']?.toString() ?? 'اختبار' : _text(assessment['title'])),
                    subtitle: Text('الأسئلة: ${(assessment['questions'] as List? ?? const []).length} • المحاولات القصوى: ${assessment['maxAttempts'] ?? '—'}'),
                    trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'سجل المحاولات', icon: const Icon(Icons.history),
                        onPressed: () async {
                          try {
                            final attempts = await _assessmentAttempts(levelId, assessment['id'].toString());
                            if (!context.mounted) return;
                            await showDialog<void>(context: context, builder: (ctx) => Directionality(
                              textDirection: TextDirection.rtl,
                              child: AlertDialog(
                                title: const Text('محاولات الاختبار'),
                                content: SizedBox(width: 420, child: attempts.isEmpty
                                  ? const Text('لا توجد محاولات مسجلة.')
                                  : ListView(shrinkWrap: true, children: [
                                      for (var index = 0; index < attempts.length; index++) ...[
                                        ListTile(
                                          leading: CircleAvatar(child: Text('${attempts.length - index}')),
                                          title: Text('الدرجة: ${attempts[index]['score'] ?? '—'} من ${attempts[index]['maxScore'] ?? '—'}'),
                                          subtitle: Text([
                                            'النتيجة: ${attempts[index]['passed'] == true ? 'ناجح' : attempts[index]['passed'] == false ? 'غير ناجح' : 'لم تُسلّم بعد'}',
                                            'نسخة الاختبار: ${attempts[index]['assessmentVersion'] ?? '—'}',
                                            'بدأت: ${attempts[index]['startedAt'] ?? '—'}',
                                            if (attempts[index]['submittedAt'] != null) 'سُلّمت: ${attempts[index]['submittedAt']}',
                                          ].join(' • ')),
                                        ),
                                        if (index < attempts.length - 1) const Divider(height: 1),
                                      ],
                                    ])),
                                actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق'))],
                              ),
                            ));
                          } catch (error) {
                            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
                          }
                        }),
                      IconButton(tooltip: 'بدء الاختبار', icon: const Icon(Icons.play_arrow),
                        onPressed: () => _takeAssessment(levelId, assessment)),
                    ]),
                  ),
                ),
            ],
            if (sessions.isNotEmpty) ...[
              const Divider(),
              const ListTile(leading: Icon(Icons.video_camera_front_outlined), title: Text('الجلسات المباشرة')),
              for (final session in sessions)
                ListTile(
                  title: Text(_text(session['title']).isEmpty ? 'جلسة مباشرة' : _text(session['title'])),
                  subtitle: Text('${session['startsAt'] ?? ''} • ${session['durationMinutes'] ?? ''} دقيقة'),
                  trailing: IconButton(icon: const Icon(Icons.open_in_new),
                    onPressed: () => _openLink(session['meetingUrl']?.toString() ?? '')),
                ),
            ],
          ],
        ));
      },
    );
  }

  Widget _buildLesson(String levelId, Map<String, dynamic> lesson) {
    final lessonId = lesson['id']?.toString() ?? '';
    if (lessonId.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<Map<String, dynamic>>(
      future: _loadProgress(levelId, lessonId),
      builder: (context, snapshot) {
        final progress = snapshot.data ?? const <String, dynamic>{};
        final state = progress['state']?.toString() ?? 'not_started';
        final percent = (progress['progressPercent'] as num?)?.toInt() ?? 0;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
          leading: Icon(state == 'completed' ? Icons.check_circle : Icons.play_circle_outline,
            color: state == 'completed' ? Colors.green : null),
          title: Text(_text(lesson['title']).isEmpty ? lessonId : _text(lesson['title'])),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_text(lesson['content']).isNotEmpty) Text(_text(lesson['content']), maxLines: 3, overflow: TextOverflow.ellipsis),
            if (snapshot.connectionState == ConnectionState.waiting) const LinearProgressIndicator(),
            if (snapshot.hasError) const Text('تعذر قراءة تقدم الدرس.'),
            Text(state == 'completed' ? 'مكتمل' : 'التقدم: $percent%'),
          ]),
          trailing: _saving.contains('$levelId/$lessonId') ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator())
            : PopupMenuButton<String>(
              tooltip: 'تحديث حالة الدرس',
              onSelected: (value) => _saveProgress(levelId, lessonId, state: value, percent: value == 'completed' ? 100 : 50),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'in_progress', child: Text('بدأت الدرس')),
                PopupMenuItem(value: 'completed', child: Text('إكمال الدرس')),
              ],
            ),
          ),
          _buildMedia(lesson['media'], levelId: levelId, lessonId: lessonId),
        ]);
      },
    );
  }
}
