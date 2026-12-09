import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';
import 'package:url_launcher/url_launcher.dart';

/// Dedicated authoring workspace for lesson and assessment content.
/// Course and level documents remain separate JSON files on the content store.
class CourseAuthoringPage extends StatefulWidget {
  const CourseAuthoringPage({
    super.key,
    required this.apiBaseUrl,
    required this.academyId,
    required this.courseId,
    required this.course,
  });

  final String apiBaseUrl;
  final String academyId;
  final String courseId;
  final Map<String, dynamic> course;

  @override
  State<CourseAuthoringPage> createState() => _CourseAuthoringPageState();
}

class _CourseAuthoringPageState extends State<CourseAuthoringPage> {
  static const _storage = FlutterSecureStorage();
  late Map<String, dynamic> _course;
  String? _selectedLevelId;
  Map<String, dynamic>? _level;
  bool _loading = false;
  bool _saving = false;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _course = Map<String, dynamic>.from(widget.course);
  }

  List<Map<String, dynamic>> get _levels =>
      (_course['levelRefs'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

  Future<String> _token() async {
    final value = await _storage.read(key: 'access_token');
    if (value == null || value.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return value;
  }

  Uri _levelUri(String levelId) => Uri.parse(
      '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/$levelId');

  Future<void> _loadLevel(String id) async {
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
      _selectedLevelId = id;
    });
    try {
      final token = await _token();
      final response = await http.get(_levelUri(id), headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? 'تعذر تحميل المستوى'
            : 'تعذر تحميل المستوى');
      }
      if (mounted) setState(() => _level = Map<String, dynamic>.from(decoded));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshLevel() async {
    final id = _selectedLevelId;
    if (id != null) await _loadLevel(id);
  }

  Future<void> _addUnit() async {
    if (_level == null || _selectedLevelId == null) return;
    final id = TextEditingController();
    final ar = TextEditingController();
    final en = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة وحدة تعليمية'),
          content: SizedBox(width: 520, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الوحدة')),
            TextField(controller: ar, decoration: const InputDecoration(labelText: 'اسم الوحدة بالعربية')),
            TextField(controller: en, decoration: const InputDecoration(labelText: 'اسم الوحدة بالإنجليزية')),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      final unitId = id.text.trim();
      final units = (_level!['units'] as List? ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map)).toList();
      if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final bodyAr = TextEditingController();
    final bodyEn = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة درس'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(children: [
                TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الدرس (إنجليزي)')),
                TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                TextField(controller: bodyAr, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'محتوى الدرس بالعربية')),
                TextField(controller: bodyEn, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Lesson content (English)')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إضافة الدرس')),
          ],
        ),
      ),
    );
    if (result != true) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
      return;
    }
    final lessonId = id.text.trim();
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(lessonId)
        || titleAr.text.trim().isEmpty && titleEn.text.trim().isEmpty) {
      setState(() => _error = 'أدخل معرّفاً صحيحاً وعنواناً بالعربية أو الإنجليزية.');
      id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
      return;
    }
    await _write(
      method: 'POST',
      path: '/levels/${_selectedLevelId!}/lessons',
      body: {
        'unitId': unitId,
        'placement': 'end',
        'anchorLessonId': null,
        'expectedVersion': _level?['version'] ?? 1,
        'lesson': {
          'id': lessonId,
          'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
          'content': {'ar': bodyAr.text, 'en': bodyEn.text},
          'contentType': 'article',
          'status': 'draft',
          'reviewStatus': 'needs_review',
          'contentVersion': 1,
          'resources': [],
        },
      },
    );
    id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
  }

  Future<void> _editLesson(Map<String, dynamic> lesson) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(lesson),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تحرير الدرس: ${lesson['id']}'),
          content: SizedBox(
            width: 760,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'حرّر العنوان والمحتوى والموارد بصيغة JSON. لا تغيّر معرّف الدرس.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الدرس')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
        await _write(
          method: 'PUT',
          path: '/levels/${_selectedLevelId!}/lessons/${lesson['id']}',
          body: {'expectedVersion': _level?['version'] ?? 1, 'document': document},
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'JSON غير صالح: $error');
      }
    }
    controller.dispose();
  }

  Future<void> _addAssessment() async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final questions = TextEditingController(text: const JsonEncoder.withIndent('  ').convert([
      {
        'id': 'question-1',
        'type': 'single_choice',
        'prompt': {'ar': 'اكتب السؤال هنا', 'en': 'Enter the question'},
        'options': [
          {'id': 'option-a', 'text': {'ar': 'الخيار الأول', 'en': 'Option A'}},
          {'id': 'option-b', 'text': {'ar': 'الخيار الثاني', 'en': 'Option B'}}
        ],
        'correctOptionId': 'option-a',
        'points': 1,
        'feedback': {'ar': '', 'en': ''}
      }
    ]));
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء اختبار للمستوى'),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(children: [
                TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الاختبار')),
                TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'اسم الاختبار بالعربية')),
                TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'اسم الاختبار بالإنجليزية')),
                const SizedBox(height: 8),
                const Align(alignment: AlignmentDirectional.centerStart, child: Text('الأسئلة والخيارات والإجابات الصحيحة (JSON)')),
                TextField(controller: questions, minLines: 12, maxLines: 24, decoration: const InputDecoration(border: OutlineInputBorder())),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إنشاء الاختبار')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final assessmentId = id.text.trim();
        final parsedQuestions = jsonDecode(questions.text);
        if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(assessmentId)
            || titleAr.text.trim().isEmpty && titleEn.text.trim().isEmpty
            || parsedQuestions is! List || parsedQuestions.isEmpty) {
          throw const FormatException('تحقق من المعرّف والعنوان ووجود سؤال واحد على الأقل.');
        }
        await _write(
          method: 'POST',
          path: '/levels/${_selectedLevelId!}/assessments',
          body: {
            'expectedVersion': _level?['version'] ?? 1,
            'document': {
              'id': assessmentId,
              'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
              'questions': parsedQuestions,
              'maxAttempts': 3,
              'passThresholdPercent': 60,
              'status': 'draft',
              'reviewStatus': 'needs_review',
              'version': 1,
            },
          },
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'تعذر إنشاء الاختبار: $error');
      }
    }
    id.dispose(); titleAr.dispose(); titleEn.dispose(); questions.dispose();
  }

  Future<void> _editAssessment(Map<String, dynamic> assessment) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(assessment),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تحرير الاختبار: ${assessment['id']}'),
          content: SizedBox(width: 760, child: TextField(
            controller: controller, minLines: 14, maxLines: 28,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الاختبار')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
        await _write(
          method: 'PUT',
          path: '/levels/${_selectedLevelId!}/assessments/${assessment['id']}',
          body: {'expectedVersion': _level?['version'] ?? 1, 'document': document},
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'تعذر حفظ الاختبار: $error');
      }
    }
    controller.dispose();
  }

  Future<void> _uploadMedia({String? unitId, String? lessonId}) async {
    if (_selectedLevelId == null || _level == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('رفع ملف PDF'), onTap: () => Navigator.pop(context, 'pdf')),
        ListTile(leading: const Icon(Icons.video_library_outlined), title: const Text('رفع فيديو MP4 أو WebM'), onTap: () => Navigator.pop(context, 'video')),
      ])),
    );
    if (choice == null) return;
    final picked = await FilePicker.platform.pickFiles(
      type: choice == 'pdf' ? FileType.custom : FileType.video,
      allowedExtensions: choice == 'pdf' ? ['pdf'] : ['mp4', 'webm'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error = 'تعذر قراءة الملف. أعد اختياره من الجهاز.');
      return;
    }
    final token = await _token();
    final uri = Uri.parse(
      '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/$_selectedLevelId/media',
    );
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['kind'] = choice
      ..fields['expectedVersion'] = '${_level!['version'] ?? 1}'
      ..files.add(http.MultipartFile.fromBytes(
        'file', bytes, filename: file.name,
        contentType: choice == 'pdf'
            ? MediaType('application', 'pdf')
            : MediaType('video', file.extension?.toLowerCase() == 'webm' ? 'webm' : 'mp4'),
      ));
    if (lessonId != null) {
      request.fields['lessonId'] = lessonId;
    } else if (unitId != null) {
      request.fields['unitId'] = unitId;
    }
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final streamed = await request.send().timeout(const Duration(minutes: 30));
      final response = await http.Response.fromStream(streamed);
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل رفع الملف'
            : 'فشل رفع الملف (HTTP ${response.statusCode})');
      }
      if (mounted) setState(() => _message = 'تم رفع الملف وربطه بالمحتوى بنجاح.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addMeetSession() async {
    if (_selectedLevelId == null || _level == null) return;
    final id = TextEditingController(text: 'meet-${DateTime.now().millisecondsSinceEpoch}');
    final title = TextEditingController();
    final url = TextEditingController();
    final startsAt = TextEditingController();
    final duration = TextEditingController(text: '60');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة جلسة Google Meet'),
          content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(children: [
            TextField(controller: id, decoration: const InputDecoration(labelText: 'المعرّف')),
            TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان الجلسة')),
            TextField(controller: url, decoration: const InputDecoration(labelText: 'رابط Google Meet')),
            TextField(controller: startsAt, decoration: const InputDecoration(labelText: 'موعد البداية ISO 8601 (مثال: 2026-12-15T18:00:00+03:00)')),
            TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة بالدقائق')),
          ]))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الجلسة')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      final parsed = Uri.tryParse(url.text.trim());
      final minutes = int.tryParse(duration.text.trim());
      final date = DateTime.tryParse(startsAt.text.trim());
      if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}    required String method,
    required String path,
    required Map<String, dynamic> body,
  }) async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final uri = Uri.parse(
        '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}$path',
      );
      final response = method == 'POST'
          ? await http.post(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25))
          : await http.put(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25));
      final decoded = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل الحفظ'
            : 'فشل الحفظ (HTTP ${response.statusCode})');
      }
      setState(() => _message = 'تم الحفظ كمسودة، وتحتاج التغييرات إلى المراجعة قبل النشر.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('استوديو إعداد المحتوى'),
        actions: [
          IconButton(
            tooltip: 'تحديث المستوى',
            onPressed: _loading || _selectedLevelId == null ? null : _refreshLevel,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('الدورة: ${widget.courseId}', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_levels.isEmpty)
                  const Text('لا توجد مستويات في هذه الدورة. أضف مستوى من شاشة إدارة الدورة أولاً.'),
                for (final level in _levels)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.layers_outlined),
                      title: Text(_localized(level['title']) ?? level['id'].toString()),
                      subtitle: Text('الحالة: ${level['status'] ?? 'draft'} • المراجعة: ${level['reviewStatus'] ?? 'needs_review'}'),
                      trailing: const Icon(Icons.chevron_left),
                      selected: _selectedLevelId == level['id'],
                      onTap: () => _loadLevel(level['id'].toString()),
                    ),
                  ),
                if (_error != null) _notice(_error!, isError: true),
                if (_message != null) _notice(_message!),
                if (_level != null) ...[
                  const Divider(height: 28),
                  Text(_localized(_level!['title']) ?? _selectedLevelId!,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('إصدار المحتوى: ${_level!['version'] ?? 1} • الحالة: ${_level!['status'] ?? 'draft'}'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: _saving ? null : () => _uploadMedia(),
                      icon: const Icon(Icons.attach_file),
                      label: const Text('إرفاق PDF أو فيديو بالمستوى'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _addMeetSession,
                      icon: const Icon(Icons.video_call_outlined),
                      label: const Text('إضافة Google Meet'),
                    ),
                  ]),
                  if ((_level!['liveSessions'] as List? ?? const []).isNotEmpty)
                    ...(_level!['liveSessions'] as List).whereType<Map>().map((session) => ListTile(
                      leading: const Icon(Icons.video_call_outlined),
                      title: Text(_localized(session['title']) ?? session['id'].toString()),
                      subtitle: Text('${session['startsAt'] ?? ''} → ${session['endsAt'] ?? ''}'),
                      trailing: IconButton(
                        tooltip: 'فتح رابط الجلسة',
                        onPressed: () => launchUrl(Uri.parse(session['meetingUrl'].toString()), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.open_in_new),
                      ),
                    )),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addUnit,
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('إضافة وحدة تعليمية'),
                    ),
                  ),
                  for (final unit in (_level!['units'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(_localized(unit['title']) ?? unit['id'].toString(),
                                style: Theme.of(context).textTheme.titleMedium)),
                            IconButton(
                              tooltip: 'رفع الوحدة',
                              onPressed: _saving || (_level!['units'] as List).indexOf(unit) == 0 ? null : () => _moveUnit(unit['id'].toString(), -1),
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: 'خفض الوحدة',
                              onPressed: _saving || (_level!['units'] as List).indexOf(unit) == (_level!['units'] as List).length - 1 ? null : () => _moveUnit(unit['id'].toString(), 1),
                              icon: const Icon(Icons.arrow_downward),
                            ),
                            IconButton(
                              tooltip: 'تعديل الوحدة',
                              onPressed: _saving ? null : () => _editUnit(Map<String, dynamic>.from(unit)),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'حذف الوحدة ودروسها',
                              onPressed: _saving ? null : () => _deleteUnit(Map<String, dynamic>.from(unit)),
                              icon: const Icon(Icons.delete_outline),
                            ),
                            IconButton(
                              tooltip: 'إضافة درس',
                              onPressed: _saving ? null : () => _addLesson(unit['id'].toString()),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ]),
                          for (var lessonIndex = 0; lessonIndex < (unit['lessons'] as List? ?? const []).length; lessonIndex++)
                            Builder(builder: (context) {
                              final lesson = (unit['lessons'] as List)[lessonIndex] as Map;
                              return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.menu_book_outlined),
                              title: Text(_localized(lesson['title']) ?? lesson['id'].toString()),
                              subtitle: Text('الحالة: ${lesson['status'] ?? 'draft'} • ${lesson['id']}'),
                              trailing: Wrap(spacing: 0, children: [
                                IconButton(
                                  tooltip: 'رفع الدرس',
                                  onPressed: _saving || lessonIndex == 0 ? null : () => _moveLesson(unit['id'].toString(), lesson['id'].toString(), -1),
                                  icon: const Icon(Icons.keyboard_arrow_up),
                                ),
                                IconButton(
                                  tooltip: 'خفض الدرس',
                                  onPressed: _saving || lessonIndex == (unit['lessons'] as List).length - 1 ? null : () => _moveLesson(unit['id'].toString(), lesson['id'].toString(), 1),
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                ),
                                IconButton(
                                  tooltip: 'إرفاق ملف بالدرس',
                                  onPressed: _saving ? null : () => _uploadMedia(unitId: unit['id'].toString(), lessonId: lesson['id'].toString()),
                                  icon: const Icon(Icons.attach_file),
                                ),
                                IconButton(
                                  tooltip: 'تحرير الدرس',
                                  onPressed: _saving ? null : () => _editLesson(Map<String, dynamic>.from(lesson)),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                                IconButton(
                                  tooltip: 'حذف الدرس',
                                  onPressed: _saving ? null : () => _deleteLesson(unit['id'].toString(), lesson['id'].toString()),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ]),
                            );
                            }),
                          if ((unit['lessons'] as List? ?? const []).isEmpty)
                            const Text('لا توجد دروس بعد. استخدم زر + لإضافة أول درس.'),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge)),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addAssessment,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة اختبار'),
                    ),
                  ]),
                  for (final assessment in (_level!['assessments'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localized(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('الأسئلة: ${(assessment['questions'] as List? ?? const []).length} • المحاولات: ${assessment['maxAttempts'] ?? 3} • ${assessment['status'] ?? 'draft'}'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار',
                          onPressed: _saving ? null : () => _editAssessment(Map<String, dynamic>.from(assessment)),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ),
                    ),
                  if (_saving) const LinearProgressIndicator(),
                ],
              ],
            ),
    ),
  );

  Widget _notice(String message, {bool isError = false}) => Card(
    color: isError ? Theme.of(context).colorScheme.errorContainer : Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(message),
    ),
  );

  String? _localized(dynamic value) {
    if (value is String) return value;
    if (value is Map) return value['ar']?.toString() ?? value['en']?.toString();
    return null;
  }
}
).hasMatch(id.text.trim())
          || title.text.trim().isEmpty
          || parsed == null || parsed.scheme != 'https' || parsed.host != 'meet.google.com'
          || date == null || minutes == null || minutes < 5 || minutes > 720) {
        setState(() => _error = 'تحقق من العنوان والرابط الرسمي وموعد الجلسة والمدة (5–720 دقيقة).');
      } else {
        await _write(
          method: 'POST',
          path: '/levels/$_selectedLevelId/live-sessions',
          body: {
            'expectedVersion': _level!['version'] ?? 1,
            'session': {
              'id': id.text.trim(),
              'title': {'ar': title.text.trim(), 'en': title.text.trim()},
              'provider': 'google_meet',
              'meetingUrl': parsed.toString(),
              'startsAt': date.toIso8601String(),
              'endsAt': date.add(Duration(minutes: minutes)).toIso8601String(),
              'status': 'scheduled',
            },
          },
        );
      }
    }
    id.dispose(); title.dispose(); url.dispose(); startsAt.dispose(); duration.dispose();
  }

  Future<void> _write({
    required String method,
    required String path,
    required Map<String, dynamic> body,
  }) async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final uri = Uri.parse(
        '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}$path',
      );
      final response = method == 'POST'
          ? await http.post(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25))
          : await http.put(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25));
      final decoded = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل الحفظ'
            : 'فشل الحفظ (HTTP ${response.statusCode})');
      }
      setState(() => _message = 'تم الحفظ كمسودة، وتحتاج التغييرات إلى المراجعة قبل النشر.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('استوديو إعداد المحتوى'),
        actions: [
          IconButton(
            tooltip: 'تحديث المستوى',
            onPressed: _loading || _selectedLevelId == null ? null : _refreshLevel,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('الدورة: ${widget.courseId}', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_levels.isEmpty)
                  const Text('لا توجد مستويات في هذه الدورة. أضف مستوى من شاشة إدارة الدورة أولاً.'),
                for (final level in _levels)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.layers_outlined),
                      title: Text(_localized(level['title']) ?? level['id'].toString()),
                      subtitle: Text('الحالة: ${level['status'] ?? 'draft'} • المراجعة: ${level['reviewStatus'] ?? 'needs_review'}'),
                      trailing: const Icon(Icons.chevron_left),
                      selected: _selectedLevelId == level['id'],
                      onTap: () => _loadLevel(level['id'].toString()),
                    ),
                  ),
                if (_error != null) _notice(_error!, isError: true),
                if (_message != null) _notice(_message!),
                if (_level != null) ...[
                  const Divider(height: 28),
                  Text(_localized(_level!['title']) ?? _selectedLevelId!,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('إصدار المحتوى: ${_level!['version'] ?? 1} • الحالة: ${_level!['status'] ?? 'draft'}'),
                  const SizedBox(height: 12),
                  for (final unit in (_level!['units'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(_localized(unit['title']) ?? unit['id'].toString(),
                                style: Theme.of(context).textTheme.titleMedium)),
                            IconButton(
                              tooltip: 'إضافة درس',
                              onPressed: _saving ? null : () => _addLesson(unit['id'].toString()),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ]),
                          for (final lesson in (unit['lessons'] as List? ?? const []).whereType<Map>())
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.menu_book_outlined),
                              title: Text(_localized(lesson['title']) ?? lesson['id'].toString()),
                              subtitle: Text('الحالة: ${lesson['status'] ?? 'draft'} • ${lesson['id']}'),
                              trailing: IconButton(
                                tooltip: 'تحرير الدرس',
                                onPressed: _saving ? null : () => _editLesson(Map<String, dynamic>.from(lesson)),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            ),
                          if ((unit['lessons'] as List? ?? const []).isEmpty)
                            const Text('لا توجد دروس بعد. استخدم زر + لإضافة أول درس.'),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge)),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addAssessment,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة اختبار'),
                    ),
                  ]),
                  for (final assessment in (_level!['assessments'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localized(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('الأسئلة: ${(assessment['questions'] as List? ?? const []).length} • المحاولات: ${assessment['maxAttempts'] ?? 3} • ${assessment['status'] ?? 'draft'}'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار',
                          onPressed: _saving ? null : () => _editAssessment(Map<String, dynamic>.from(assessment)),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ),
                    ),
                  if (_saving) const LinearProgressIndicator(),
                ],
              ],
            ),
    ),
  );

  Widget _notice(String message, {bool isError = false}) => Card(
    color: isError ? Theme.of(context).colorScheme.errorContainer : Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(message),
    ),
  );

  String? _localized(dynamic value) {
    if (value is String) return value;
    if (value is Map) return value['ar']?.toString() ?? value['en']?.toString();
    return null;
  }
}
).hasMatch(unitId)
          || ar.text.trim().isEmpty && en.text.trim().isEmpty
          || units.any((item) => item['id'] == unitId)) {
        setState(() => _error = 'معرّف الوحدة غير صالح أو مكرر، أو لم تدخل اسماً لها.');
      } else {
        final document = Map<String, dynamic>.from(_level!);
        units.add({
          'id': unitId,
          'title': {'ar': ar.text.trim(), 'en': en.text.trim()},
          'order': (units.length + 1) * 1000,
          'lessons': [],
          'media': {'videos': [], 'pdfs': []},
        });
        document['units'] = units;
        await _write(
          method: 'PUT',
          path: '/levels/$_selectedLevelId',
          body: {'expectedVersion': _level!['version'] ?? 1, 'document': document},
        );
      }
    }
    id.dispose(); ar.dispose(); en.dispose();
  }

  Future<void> _saveLevelDocument(Map<String, dynamic> document) async {
    if (_level == null || _selectedLevelId == null) return;
    await _write(method: 'PUT', path: '/levels/$_selectedLevelId', body: {
      'expectedVersion': _level!['version'] ?? 1, 'document': document,
    });
  }

  Future<void> _moveUnit(String unitId, int delta) async {
    if (_level == null) return;
    final document = Map<String, dynamic>.from(jsonDecode(jsonEncode(_level!)) as Map);
    final units = (document['units'] as List? ?? const []).map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final index = units.indexWhere((item) => item['id'] == unitId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= units.length) return;
    final moved = units.removeAt(index); units.insert(target, moved);
    for (var i = 0; i < units.length; i++) { units[i]['order'] = (i + 1) * 1000; }
    document['units'] = units;
    await _saveLevelDocument(document);
  }

  Future<void> _moveLesson(String unitId, String lessonId, int delta) async {
    if (_level == null) return;
    final document = Map<String, dynamic>.from(jsonDecode(jsonEncode(_level!)) as Map);
    final units = (document['units'] as List? ?? const []).map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final ui = units.indexWhere((item) => item['id'] == unitId); if (ui < 0) return;
    final lessons = (units[ui]['lessons'] as List? ?? const []).map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final index = lessons.indexWhere((item) => item['id'] == lessonId); final target = index + delta;
    if (index < 0 || target < 0 || target >= lessons.length) return;
    final moved = lessons.removeAt(index); lessons.insert(target, moved);
    for (var i = 0; i < lessons.length; i++) { lessons[i]['order'] = (i + 1) * 1000; }
    units[ui]['lessons'] = lessons; document['units'] = units;
    await _saveLevelDocument(document);
  }

  Future<void> _editUnit(Map<String, dynamic> unit) async {
    final current = unit['title'] is Map ? Map<String, dynamic>.from(unit['title']) : <String, dynamic>{};
    final ar = TextEditingController(text: current['ar']?.toString() ?? '');
    final en = TextEditingController(text: current['en']?.toString() ?? '');
    final accepted = await showDialog<bool>(context: context, builder: (dialog) => Directionality(
      textDirection: TextDirection.rtl, child: AlertDialog(title: const Text('تعديل الوحدة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: ar, decoration: const InputDecoration(labelText: 'الاسم بالعربية')),
          TextField(controller: en, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية')),
        ]), actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ')),
        ])));
    if (accepted == true && (ar.text.trim().isNotEmpty || en.text.trim().isNotEmpty) && _level != null) {
      final document = Map<String, dynamic>.from(jsonDecode(jsonEncode(_level!)) as Map);
      final units = (document['units'] as List? ?? const []).map((item) => Map<String, dynamic>.from(item as Map)).toList();
      final index = units.indexWhere((item) => item['id'] == unit['id']);
      if (index >= 0) { units[index]['title'] = {'ar': ar.text.trim(), 'en': en.text.trim()}; document['units'] = units; await _saveLevelDocument(document); }
    }
    ar.dispose(); en.dispose();
  }

  Future<void> _deleteUnit(Map<String, dynamic> unit) async {
    final hasLessons = (unit['lessons'] as List? ?? const []).isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف الوحدة؟'),
          content: Text(hasLessons
              ? 'ستُحذف الوحدة وجميع دروسها من محتوى المستوى. لا يمكن التراجع عن الحفظ.'
              : 'سيتم حذف هذه الوحدة من المستوى.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حذف الوحدة')),
          ],
        ),
      ),
    );
    if (confirmed != true || _level == null) return;
    final document = Map<String, dynamic>.from(jsonDecode(jsonEncode(_level!)) as Map);
    final units = (document['units'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .where((item) => item['id'] != unit['id']).toList();
    for (var i = 0; i < units.length; i++) {
      units[i]['order'] = (i + 1) * 1000;
    }
    document['units'] = units;
    await _saveLevelDocument(document);
  }

  Future<void> _deleteLesson(String unitId, String lessonId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف الدرس؟'),
          content: const Text('سيُحذف الدرس من الوحدة. لا يمكن التراجع عن الحفظ.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حذف الدرس')),
          ],
        ),
      ),
    );
    if (confirmed != true || _level == null) return;
    final document = Map<String, dynamic>.from(jsonDecode(jsonEncode(_level!)) as Map);
    final units = (document['units'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map)).toList();
    final ui = units.indexWhere((item) => item['id'] == unitId);
    if (ui < 0) return;
    final lessons = (units[ui]['lessons'] as List? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .where((item) => item['id'] != lessonId).toList();
    for (var i = 0; i < lessons.length; i++) {
      lessons[i]['order'] = (i + 1) * 1000;
    }
    units[ui]['lessons'] = lessons;
    document['units'] = units;
    await _saveLevelDocument(document);
  }

  Future<void> _addLesson(String unitId) async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final bodyAr = TextEditingController();
    final bodyEn = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة درس'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(children: [
                TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الدرس (إنجليزي)')),
                TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                TextField(controller: bodyAr, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'محتوى الدرس بالعربية')),
                TextField(controller: bodyEn, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Lesson content (English)')),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إضافة الدرس')),
          ],
        ),
      ),
    );
    if (result != true) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
      return;
    }
    final lessonId = id.text.trim();
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(lessonId)
        || titleAr.text.trim().isEmpty && titleEn.text.trim().isEmpty) {
      setState(() => _error = 'أدخل معرّفاً صحيحاً وعنواناً بالعربية أو الإنجليزية.');
      id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
      return;
    }
    await _write(
      method: 'POST',
      path: '/levels/${_selectedLevelId!}/lessons',
      body: {
        'unitId': unitId,
        'placement': 'end',
        'anchorLessonId': null,
        'expectedVersion': _level?['version'] ?? 1,
        'lesson': {
          'id': lessonId,
          'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
          'content': {'ar': bodyAr.text, 'en': bodyEn.text},
          'contentType': 'article',
          'status': 'draft',
          'reviewStatus': 'needs_review',
          'contentVersion': 1,
          'resources': [],
        },
      },
    );
    id.dispose(); titleAr.dispose(); titleEn.dispose(); bodyAr.dispose(); bodyEn.dispose();
  }

  Future<void> _editLesson(Map<String, dynamic> lesson) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(lesson),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تحرير الدرس: ${lesson['id']}'),
          content: SizedBox(
            width: 760,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'حرّر العنوان والمحتوى والموارد بصيغة JSON. لا تغيّر معرّف الدرس.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الدرس')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
        await _write(
          method: 'PUT',
          path: '/levels/${_selectedLevelId!}/lessons/${lesson['id']}',
          body: {'expectedVersion': _level?['version'] ?? 1, 'document': document},
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'JSON غير صالح: $error');
      }
    }
    controller.dispose();
  }

  Future<void> _addAssessment() async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final questions = TextEditingController(text: const JsonEncoder.withIndent('  ').convert([
      {
        'id': 'question-1',
        'type': 'single_choice',
        'prompt': {'ar': 'اكتب السؤال هنا', 'en': 'Enter the question'},
        'options': [
          {'id': 'option-a', 'text': {'ar': 'الخيار الأول', 'en': 'Option A'}},
          {'id': 'option-b', 'text': {'ar': 'الخيار الثاني', 'en': 'Option B'}}
        ],
        'correctOptionId': 'option-a',
        'points': 1,
        'feedback': {'ar': '', 'en': ''}
      }
    ]));
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء اختبار للمستوى'),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(children: [
                TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الاختبار')),
                TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'اسم الاختبار بالعربية')),
                TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'اسم الاختبار بالإنجليزية')),
                const SizedBox(height: 8),
                const Align(alignment: AlignmentDirectional.centerStart, child: Text('الأسئلة والخيارات والإجابات الصحيحة (JSON)')),
                TextField(controller: questions, minLines: 12, maxLines: 24, decoration: const InputDecoration(border: OutlineInputBorder())),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('إنشاء الاختبار')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final assessmentId = id.text.trim();
        final parsedQuestions = jsonDecode(questions.text);
        if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(assessmentId)
            || titleAr.text.trim().isEmpty && titleEn.text.trim().isEmpty
            || parsedQuestions is! List || parsedQuestions.isEmpty) {
          throw const FormatException('تحقق من المعرّف والعنوان ووجود سؤال واحد على الأقل.');
        }
        await _write(
          method: 'POST',
          path: '/levels/${_selectedLevelId!}/assessments',
          body: {
            'expectedVersion': _level?['version'] ?? 1,
            'document': {
              'id': assessmentId,
              'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
              'questions': parsedQuestions,
              'maxAttempts': 3,
              'passThresholdPercent': 60,
              'status': 'draft',
              'reviewStatus': 'needs_review',
              'version': 1,
            },
          },
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'تعذر إنشاء الاختبار: $error');
      }
    }
    id.dispose(); titleAr.dispose(); titleEn.dispose(); questions.dispose();
  }

  Future<void> _editAssessment(Map<String, dynamic> assessment) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(assessment),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تحرير الاختبار: ${assessment['id']}'),
          content: SizedBox(width: 760, child: TextField(
            controller: controller, minLines: 14, maxLines: 28,
            decoration: const InputDecoration(border: OutlineInputBorder()),
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الاختبار')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      try {
        final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
        await _write(
          method: 'PUT',
          path: '/levels/${_selectedLevelId!}/assessments/${assessment['id']}',
          body: {'expectedVersion': _level?['version'] ?? 1, 'document': document},
        );
      } catch (error) {
        if (mounted) setState(() => _error = 'تعذر حفظ الاختبار: $error');
      }
    }
    controller.dispose();
  }

  Future<void> _uploadMedia({String? unitId, String? lessonId}) async {
    if (_selectedLevelId == null || _level == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.picture_as_pdf), title: const Text('رفع ملف PDF'), onTap: () => Navigator.pop(context, 'pdf')),
        ListTile(leading: const Icon(Icons.video_library_outlined), title: const Text('رفع فيديو MP4 أو WebM'), onTap: () => Navigator.pop(context, 'video')),
      ])),
    );
    if (choice == null) return;
    final picked = await FilePicker.platform.pickFiles(
      type: choice == 'pdf' ? FileType.custom : FileType.video,
      allowedExtensions: choice == 'pdf' ? ['pdf'] : ['mp4', 'webm'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() => _error = 'تعذر قراءة الملف. أعد اختياره من الجهاز.');
      return;
    }
    final token = await _token();
    final uri = Uri.parse(
      '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/$_selectedLevelId/media',
    );
    final request = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['kind'] = choice
      ..fields['expectedVersion'] = '${_level!['version'] ?? 1}'
      ..files.add(http.MultipartFile.fromBytes(
        'file', bytes, filename: file.name,
        contentType: choice == 'pdf'
            ? MediaType('application', 'pdf')
            : MediaType('video', file.extension?.toLowerCase() == 'webm' ? 'webm' : 'mp4'),
      ));
    if (lessonId != null) {
      request.fields['lessonId'] = lessonId;
    } else if (unitId != null) {
      request.fields['unitId'] = unitId;
    }
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final streamed = await request.send().timeout(const Duration(minutes: 30));
      final response = await http.Response.fromStream(streamed);
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل رفع الملف'
            : 'فشل رفع الملف (HTTP ${response.statusCode})');
      }
      if (mounted) setState(() => _message = 'تم رفع الملف وربطه بالمحتوى بنجاح.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addMeetSession() async {
    if (_selectedLevelId == null || _level == null) return;
    final id = TextEditingController(text: 'meet-${DateTime.now().millisecondsSinceEpoch}');
    final title = TextEditingController();
    final url = TextEditingController();
    final startsAt = TextEditingController();
    final duration = TextEditingController(text: '60');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة جلسة Google Meet'),
          content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(children: [
            TextField(controller: id, decoration: const InputDecoration(labelText: 'المعرّف')),
            TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان الجلسة')),
            TextField(controller: url, decoration: const InputDecoration(labelText: 'رابط Google Meet')),
            TextField(controller: startsAt, decoration: const InputDecoration(labelText: 'موعد البداية ISO 8601 (مثال: 2026-12-15T18:00:00+03:00)')),
            TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة بالدقائق')),
          ]))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('حفظ الجلسة')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      final parsed = Uri.tryParse(url.text.trim());
      final minutes = int.tryParse(duration.text.trim());
      final date = DateTime.tryParse(startsAt.text.trim());
      if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}    required String method,
    required String path,
    required Map<String, dynamic> body,
  }) async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final uri = Uri.parse(
        '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}$path',
      );
      final response = method == 'POST'
          ? await http.post(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25))
          : await http.put(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25));
      final decoded = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل الحفظ'
            : 'فشل الحفظ (HTTP ${response.statusCode})');
      }
      setState(() => _message = 'تم الحفظ كمسودة، وتحتاج التغييرات إلى المراجعة قبل النشر.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('استوديو إعداد المحتوى'),
        actions: [
          IconButton(
            tooltip: 'تحديث المستوى',
            onPressed: _loading || _selectedLevelId == null ? null : _refreshLevel,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('الدورة: ${widget.courseId}', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_levels.isEmpty)
                  const Text('لا توجد مستويات في هذه الدورة. أضف مستوى من شاشة إدارة الدورة أولاً.'),
                for (final level in _levels)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.layers_outlined),
                      title: Text(_localized(level['title']) ?? level['id'].toString()),
                      subtitle: Text('الحالة: ${level['status'] ?? 'draft'} • المراجعة: ${level['reviewStatus'] ?? 'needs_review'}'),
                      trailing: const Icon(Icons.chevron_left),
                      selected: _selectedLevelId == level['id'],
                      onTap: () => _loadLevel(level['id'].toString()),
                    ),
                  ),
                if (_error != null) _notice(_error!, isError: true),
                if (_message != null) _notice(_message!),
                if (_level != null) ...[
                  const Divider(height: 28),
                  Text(_localized(_level!['title']) ?? _selectedLevelId!,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('إصدار المحتوى: ${_level!['version'] ?? 1} • الحالة: ${_level!['status'] ?? 'draft'}'),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: _saving ? null : () => _uploadMedia(),
                      icon: const Icon(Icons.attach_file),
                      label: const Text('إرفاق PDF أو فيديو بالمستوى'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _addMeetSession,
                      icon: const Icon(Icons.video_call_outlined),
                      label: const Text('إضافة Google Meet'),
                    ),
                  ]),
                  if ((_level!['liveSessions'] as List? ?? const []).isNotEmpty)
                    ...(_level!['liveSessions'] as List).whereType<Map>().map((session) => ListTile(
                      leading: const Icon(Icons.video_call_outlined),
                      title: Text(_localized(session['title']) ?? session['id'].toString()),
                      subtitle: Text('${session['startsAt'] ?? ''} → ${session['endsAt'] ?? ''}'),
                      trailing: IconButton(
                        tooltip: 'فتح رابط الجلسة',
                        onPressed: () => launchUrl(Uri.parse(session['meetingUrl'].toString()), mode: LaunchMode.externalApplication),
                        icon: const Icon(Icons.open_in_new),
                      ),
                    )),
                  const SizedBox(height: 12),
                  for (final unit in (_level!['units'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(_localized(unit['title']) ?? unit['id'].toString(),
                                style: Theme.of(context).textTheme.titleMedium)),
                            IconButton(
                              tooltip: 'إضافة درس',
                              onPressed: _saving ? null : () => _addLesson(unit['id'].toString()),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ]),
                          for (final lesson in (unit['lessons'] as List? ?? const []).whereType<Map>())
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.menu_book_outlined),
                              title: Text(_localized(lesson['title']) ?? lesson['id'].toString()),
                              subtitle: Text('الحالة: ${lesson['status'] ?? 'draft'} • ${lesson['id']}'),
                              trailing: Wrap(spacing: 0, children: [
                                IconButton(
                                  tooltip: 'إرفاق ملف بالدرس',
                                  onPressed: _saving ? null : () => _uploadMedia(unitId: unit['id'].toString(), lessonId: lesson['id'].toString()),
                                  icon: const Icon(Icons.attach_file),
                                ),
                                IconButton(
                                  tooltip: 'تحرير الدرس',
                                  onPressed: _saving ? null : () => _editLesson(Map<String, dynamic>.from(lesson)),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              ]),
                            ),
                          if ((unit['lessons'] as List? ?? const []).isEmpty)
                            const Text('لا توجد دروس بعد. استخدم زر + لإضافة أول درس.'),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge)),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addAssessment,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة اختبار'),
                    ),
                  ]),
                  for (final assessment in (_level!['assessments'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localized(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('الأسئلة: ${(assessment['questions'] as List? ?? const []).length} • المحاولات: ${assessment['maxAttempts'] ?? 3} • ${assessment['status'] ?? 'draft'}'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار',
                          onPressed: _saving ? null : () => _editAssessment(Map<String, dynamic>.from(assessment)),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ),
                    ),
                  if (_saving) const LinearProgressIndicator(),
                ],
              ],
            ),
    ),
  );

  Widget _notice(String message, {bool isError = false}) => Card(
    color: isError ? Theme.of(context).colorScheme.errorContainer : Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(message),
    ),
  );

  String? _localized(dynamic value) {
    if (value is String) return value;
    if (value is Map) return value['ar']?.toString() ?? value['en']?.toString();
    return null;
  }
}
).hasMatch(id.text.trim())
          || title.text.trim().isEmpty
          || parsed == null || parsed.scheme != 'https' || parsed.host != 'meet.google.com'
          || date == null || minutes == null || minutes < 5 || minutes > 720) {
        setState(() => _error = 'تحقق من العنوان والرابط الرسمي وموعد الجلسة والمدة (5–720 دقيقة).');
      } else {
        await _write(
          method: 'POST',
          path: '/levels/$_selectedLevelId/live-sessions',
          body: {
            'expectedVersion': _level!['version'] ?? 1,
            'session': {
              'id': id.text.trim(),
              'title': {'ar': title.text.trim(), 'en': title.text.trim()},
              'provider': 'google_meet',
              'meetingUrl': parsed.toString(),
              'startsAt': date.toIso8601String(),
              'endsAt': date.add(Duration(minutes: minutes)).toIso8601String(),
              'status': 'scheduled',
            },
          },
        );
      }
    }
    id.dispose(); title.dispose(); url.dispose(); startsAt.dispose(); duration.dispose();
  }

  Future<void> _write({
    required String method,
    required String path,
    required Map<String, dynamic> body,
  }) async {
    if (_saving) return;
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final uri = Uri.parse(
        '${widget.apiBaseUrl}/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}$path',
      );
      final response = method == 'POST'
          ? await http.post(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25))
          : await http.put(uri, headers: {
              'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
            }, body: jsonEncode(body)).timeout(const Duration(seconds: 25));
      final decoded = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? decoded['title'] ?? decoded['detail'] ?? 'فشل الحفظ'
            : 'فشل الحفظ (HTTP ${response.statusCode})');
      }
      setState(() => _message = 'تم الحفظ كمسودة، وتحتاج التغييرات إلى المراجعة قبل النشر.');
      await _refreshLevel();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('استوديو إعداد المحتوى'),
        actions: [
          IconButton(
            tooltip: 'تحديث المستوى',
            onPressed: _loading || _selectedLevelId == null ? null : _refreshLevel,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text('الدورة: ${widget.courseId}', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (_levels.isEmpty)
                  const Text('لا توجد مستويات في هذه الدورة. أضف مستوى من شاشة إدارة الدورة أولاً.'),
                for (final level in _levels)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.layers_outlined),
                      title: Text(_localized(level['title']) ?? level['id'].toString()),
                      subtitle: Text('الحالة: ${level['status'] ?? 'draft'} • المراجعة: ${level['reviewStatus'] ?? 'needs_review'}'),
                      trailing: const Icon(Icons.chevron_left),
                      selected: _selectedLevelId == level['id'],
                      onTap: () => _loadLevel(level['id'].toString()),
                    ),
                  ),
                if (_error != null) _notice(_error!, isError: true),
                if (_message != null) _notice(_message!),
                if (_level != null) ...[
                  const Divider(height: 28),
                  Text(_localized(_level!['title']) ?? _selectedLevelId!,
                      style: Theme.of(context).textTheme.headlineSmall),
                  Text('إصدار المحتوى: ${_level!['version'] ?? 1} • الحالة: ${_level!['status'] ?? 'draft'}'),
                  const SizedBox(height: 12),
                  for (final unit in (_level!['units'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(_localized(unit['title']) ?? unit['id'].toString(),
                                style: Theme.of(context).textTheme.titleMedium)),
                            IconButton(
                              tooltip: 'إضافة درس',
                              onPressed: _saving ? null : () => _addLesson(unit['id'].toString()),
                              icon: const Icon(Icons.add_circle_outline),
                            ),
                          ]),
                          for (final lesson in (unit['lessons'] as List? ?? const []).whereType<Map>())
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.menu_book_outlined),
                              title: Text(_localized(lesson['title']) ?? lesson['id'].toString()),
                              subtitle: Text('الحالة: ${lesson['status'] ?? 'draft'} • ${lesson['id']}'),
                              trailing: IconButton(
                                tooltip: 'تحرير الدرس',
                                onPressed: _saving ? null : () => _editLesson(Map<String, dynamic>.from(lesson)),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            ),
                          if ((unit['lessons'] as List? ?? const []).isEmpty)
                            const Text('لا توجد دروس بعد. استخدم زر + لإضافة أول درس.'),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge)),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addAssessment,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة اختبار'),
                    ),
                  ]),
                  for (final assessment in (_level!['assessments'] as List? ?? const []).whereType<Map>())
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localized(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('الأسئلة: ${(assessment['questions'] as List? ?? const []).length} • المحاولات: ${assessment['maxAttempts'] ?? 3} • ${assessment['status'] ?? 'draft'}'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار',
                          onPressed: _saving ? null : () => _editAssessment(Map<String, dynamic>.from(assessment)),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      ),
                    ),
                  if (_saving) const LinearProgressIndicator(),
                ],
              ],
            ),
    ),
  );

  Widget _notice(String message, {bool isError = false}) => Card(
    color: isError ? Theme.of(context).colorScheme.errorContainer : Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(message),
    ),
  );

  String? _localized(dynamic value) {
    if (value is String) return value;
    if (value is Map) return value['ar']?.toString() ?? value['en']?.toString();
    return null;
  }
}
