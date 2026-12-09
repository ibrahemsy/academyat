import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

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
