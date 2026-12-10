import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:url_launcher/url_launcher.dart';

class CourseAuthoringPage extends StatefulWidget {
  const CourseAuthoringPage({super.key, required this.apiBaseUrl, required this.academyId, required this.courseId, required this.course});
  final String apiBaseUrl, academyId, courseId;
  final Map<String, dynamic> course;
  @override
  State<CourseAuthoringPage> createState() => _CourseAuthoringPageState();
}

class _CourseAuthoringPageState extends State<CourseAuthoringPage> {
  static const _storage = FlutterSecureStorage();
  late Map<String, dynamic> _course;
  Map<String, dynamic>? _level;
  String? _selectedLevelId, _error, _message;
  bool _loading = false, _saving = false;

  @override
  void initState() { super.initState(); _course = Map<String, dynamic>.from(widget.course); }

  List<Map<String, dynamic>> _maps(dynamic v) => (v as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  List<Map<String, dynamic>> get _levels => _maps(_course['levelRefs']);
  String get _base => '/api/v1/admin/academies/' + widget.academyId + '/courses/' + widget.courseId;
  Uri _uri(String path) => Uri.parse(widget.apiBaseUrl + path);
  bool _validId(String s) => RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(s);
  String _localized(dynamic v, [String lang = 'ar']) => v is Map ? (v[lang] ?? v['ar'] ?? v['en'] ?? '').toString() : (v?.toString() ?? '');
  String _apiError(dynamic v, int status) => v is Map ? (v['code'] ?? v['detail'] ?? v['title'] ?? 'HTTP ' + status.toString()).toString() : 'فشل الطلب (HTTP ' + status.toString() + ')';
  void _showError(String s) { if (mounted) setState(() => _error = s); }
  Future<String> _token() async {
    final t = await _storage.read(key: 'access_token');
    if (t == null || t.isEmpty) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    return t;
  }

  Future<void> _loadLevel(String id) async {
    if (_loading || _saving) return;
    setState(() { _loading = true; _error = null; _message = null; _selectedLevelId = id; });
    try {
      final r = await http.get(_uri(_base + '/levels/' + id), headers: {'Authorization': 'Bearer ' + await _token()}).timeout(const Duration(seconds: 25));
      final v = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200 || v is! Map) throw Exception(_apiError(v, r.statusCode));
      if (mounted) setState(() => _level = Map<String, dynamic>.from(v));
    } catch (e) { _showError(e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<bool> _write(String method, String path, Map<String, dynamic> body) async {
    if (_saving) return false;
    setState(() { _saving = true; _error = null; _message = null; });
    var ok = false;
    try {
      final token = await _token(), uri = _uri(_base + path);
      final headers = {'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'};
      final r = method == 'POST'
        ? await http.post(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(seconds: 30))
        : await http.put(uri, headers: headers, body: jsonEncode(body)).timeout(const Duration(seconds: 30));
      final v = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200 && r.statusCode != 201) throw Exception(_apiError(v, r.statusCode));
      ok = true;
      if (mounted) setState(() => _message = 'تم الحفظ. المحتوى مسودة ويحتاج إلى المراجعة قبل النشر.');
    } catch (e) { _showError(e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _saving = false); }
    if (ok && _selectedLevelId != null) await _loadLevel(_selectedLevelId!);
    return ok;
  }

  Map<String, dynamic> _document() => Map<String, dynamic>.from(_level ?? {});
  Future<void> _saveDocument(Map<String, dynamic> doc) async {
    if (_selectedLevelId == null) return;
    await _write('PUT', '/levels/' + _selectedLevelId!, {'expectedVersion': _level?['version'] ?? 1, 'document': doc});
  }

  Future<bool> _confirm(String title, String body) async => await showDialog<bool>(context: context, builder: (c) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
    title: Text(title), content: Text(body),
    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('تأكيد'))],
  ))) ?? false;

  Future<bool?> _formDialog(String title, List<Widget> fields, {double width = 560}) => showDialog<bool>(context: context, builder: (c) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
    title: Text(title), content: SizedBox(width: width, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [for (final f in fields) ...[f, const SizedBox(height: 12)]]))),
    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('حفظ'))],
  )));
  Widget _field(TextEditingController c, String label, {bool multi = false, bool enabled = true}) => TextField(controller: c, enabled: enabled, minLines: multi ? 4 : 1, maxLines: multi ? 12 : 1, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()));

  Future<void> _unitDialog({Map<String, dynamic>? unit}) async {
    final id = TextEditingController(text: unit?['id']?.toString() ?? '');
    final ar = TextEditingController(text: _localized(unit?['title']));
    final en = TextEditingController(text: _localized(unit?['title'], 'en'));
    final accepted = await _formDialog(unit == null ? 'إضافة وحدة' : 'تعديل وحدة', [_field(id, 'معرّف الوحدة', enabled: unit == null), _field(ar, 'اسم الوحدة بالعربية'), _field(en, 'اسم الوحدة بالإنجليزية')]);
    if (accepted == true) {
      final key = id.text.trim(), doc = _document(), units = _maps(_level?['units']);
      if (!_validId(key) || (ar.text.trim().isEmpty && en.text.trim().isEmpty)) {
        _showError('تحقق من المعرّف وأدخل اسماً بالعربية أو الإنجليزية.');
      } else if (unit == null && units.any((u) => u['id'] == key)) {
        _showError('معرّف الوحدة مستخدم مسبقاً.');
      } else {
        final item = unit == null ? <String, dynamic>{'id': key, 'lessons': <dynamic>[]} : units.firstWhere((u) => u['id'] == unit['id']);
        item['title'] = {'ar': ar.text.trim(), 'en': en.text.trim()};
        if (unit == null) units.add(item);
        doc['units'] = units; await _saveDocument(doc);
      }
    }
    id.dispose(); ar.dispose(); en.dispose();
  }

  Future<void> _deleteUnit(Map<String, dynamic> unit) async {
    if (!await _confirm('حذف الوحدة؟', 'سيتم حذف جميع الدروس التابعة لها.')) return;
    final doc = _document(), units = _maps(_level?['units'])..removeWhere((u) => u['id'] == unit['id']);
    doc['units'] = units; await _saveDocument(doc);
  }

  Future<void> _lessonDialog(String unitId, {Map<String, dynamic>? lesson}) async {
    final id = TextEditingController(text: lesson?['id']?.toString() ?? '');
    final ar = TextEditingController(text: _localized(lesson?['title']));
    final en = TextEditingController(text: _localized(lesson?['title'], 'en'));
    final bodyAr = TextEditingController(text: _localized(lesson?['content']));
    final bodyEn = TextEditingController(text: _localized(lesson?['content'], 'en'));
    final accepted = await _formDialog(lesson == null ? 'إضافة درس' : 'تحرير الدرس', [
      _field(id, 'معرّف الدرس', enabled: lesson == null), _field(ar, 'عنوان الدرس بالعربية'), _field(en, 'عنوان الدرس بالإنجليزية'),
      _field(bodyAr, 'محتوى الدرس بالعربية', multi: true), _field(bodyEn, 'Lesson content (English)', multi: true),
    ]);
    if (accepted == true) {
      final key = id.text.trim();
      if (!_validId(key) || (ar.text.trim().isEmpty && en.text.trim().isEmpty)) {
        _showError('أدخل معرّفاً صحيحاً وعنواناً بالعربية أو الإنجليزية.');
      } else if (lesson == null) {
        await _write('POST', '/levels/' + _selectedLevelId! + '/lessons', {
          'unitId': unitId, 'placement': 'end', 'anchorLessonId': null, 'expectedVersion': _level?['version'] ?? 1,
          'lesson': {'id': key, 'title': {'ar': ar.text.trim(), 'en': en.text.trim()}, 'content': {'ar': bodyAr.text.trim(), 'en': bodyEn.text.trim()},
            'contentType': 'article', 'status': 'draft', 'reviewStatus': 'needs_review', 'contentVersion': 1, 'resources': <dynamic>[]},
        });
      } else {
        final doc = Map<String, dynamic>.from(lesson);
        doc['title'] = {'ar': ar.text.trim(), 'en': en.text.trim()};
        doc['content'] = {'ar': bodyAr.text.trim(), 'en': bodyEn.text.trim()};
        await _write('PUT', '/levels/' + _selectedLevelId! + '/lessons/' + lesson['id'].toString(),
          {'expectedVersion': _level?['version'] ?? 1, 'document': doc});
      }
    }
    id.dispose(); ar.dispose(); en.dispose(); bodyAr.dispose(); bodyEn.dispose();
  }

  Future<void> _deleteLesson(String unitId, String lessonId) async {
    if (!await _confirm('حذف الدرس؟', 'سيتم حذف الدرس نهائياً من الوحدة.')) return;
    final doc = _document(), units = _maps(_level?['units']), i = _maps(_level?['units']).indexWhere((u) => u['id'] == unitId);
    if (i < 0) return;
    units[i]['lessons'] = _maps(units[i]['lessons'])..removeWhere((l) => l['id'] == lessonId);
    doc['units'] = units; await _saveDocument(doc);
  }

  Future<void> _assessmentDialog({Map<String, dynamic>? assessment}) async {
    final id = TextEditingController(text: assessment?['id']?.toString() ?? '');
    final ar = TextEditingController(text: _localized(assessment?['title']));
    final en = TextEditingController(text: _localized(assessment?['title'], 'en'));
    final questions = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(assessment?['questions'] ?? [
      {'id':'question-1','type':'single_choice','prompt':{'ar':'اكتب السؤال هنا','en':'Enter question'},
       'options':[{'id':'a','text':{'ar':'الخيار الأول','en':'Option A'}},{'id':'b','text':{'ar':'الخيار الثاني','en':'Option B'}}],'correctOptionId':'a','points':1}
    ]));
    final accepted = await _formDialog(assessment == null ? 'إنشاء اختبار' : 'تحرير الاختبار', [
      _field(id, 'معرّف الاختبار', enabled: assessment == null), _field(ar, 'اسم الاختبار بالعربية'), _field(en, 'اسم الاختبار بالإنجليزية'), _field(questions, 'الأسئلة بصيغة JSON', multi: true),
    ], width: 740);
    if (accepted == true) {
      try {
        final parsed = jsonDecode(questions.text), key = id.text.trim();
        if (!_validId(key) || (ar.text.trim().isEmpty && en.text.trim().isEmpty) || parsed is! List || parsed.isEmpty) throw const FormatException('تحقق من المعرّف والعنوان وأدخل سؤالاً واحداً على الأقل.');
        final doc = assessment == null ? <String, dynamic>{} : Map<String, dynamic>.from(assessment);
        doc.addAll({'id': key, 'title': {'ar': ar.text.trim(), 'en': en.text.trim()}, 'questions': parsed,
          'maxAttempts': doc['maxAttempts'] ?? 3, 'passThresholdPercent': doc['passThresholdPercent'] ?? 60,
          'status': 'draft', 'reviewStatus': 'needs_review', 'version': doc['version'] ?? 1});
        await _write(assessment == null ? 'POST' : 'PUT',
          assessment == null ? '/levels/' + _selectedLevelId! + '/assessments' : '/levels/' + _selectedLevelId! + '/assessments/' + assessment['id'].toString(),
          {'expectedVersion': _level?['version'] ?? 1, 'document': doc});
      } catch (e) { _showError('تعذر حفظ الاختبار: ' + e.toString()); }
    }
    id.dispose(); ar.dispose(); en.dispose(); questions.dispose();
  }

  Future<void> _upload({String? unitId, String? lessonId}) async {
    if (_selectedLevelId == null || _saving) return;
    final kind = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(title: const Text('ملف PDF'), onTap: () => Navigator.pop(c, 'pdf')),
      ListTile(title: const Text('فيديو MP4 / WebM'), onTap: () => Navigator.pop(c, 'video')),
    ])));
    if (kind == null) return;
    final pick = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: kind == 'pdf' ? ['pdf'] : ['mp4','webm'], withData: kIsWeb);
    if (pick == null || pick.files.isEmpty) return;
    final file = pick.files.single;
    final maxBytes = kind == 'pdf' ? 50 * 1024 * 1024 : 2 * 1024 * 1024 * 1024;
    if (file.size <= 0 || file.size > maxBytes) {
      _showError(kind == 'pdf' ? 'حجم ملف PDF يجب ألا يتجاوز 50 ميغابايت.' : 'حجم الفيديو يتجاوز الحد المسموح (2 غيغابايت).');
      return;
    }
    if (kIsWeb && file.bytes == null) {
      _showError('تعذر قراءة الملف في المتصفح. أعد اختيار الملف.');
      return;
    }
    if (!kIsWeb && (file.path == null || file.path!.isEmpty)) {
      _showError('تعذر الوصول إلى مسار الملف على هذا الجهاز.');
      return;
    }
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final req = http.MultipartRequest('POST', _uri(_base + '/levels/' + _selectedLevelId! + '/media'))
        ..headers['Authorization'] = 'Bearer ' + await _token()
        ..fields['kind'] = kind
        ..fields['expectedVersion'] = (_level?['version'] ?? 1).toString();
      if (lessonId != null) { req.fields['lessonId'] = lessonId; } else if (unitId != null) { req.fields['unitId'] = unitId; }
      final mediaType = kind == 'pdf'
          ? MediaType('application', 'pdf')
          : MediaType('video', file.extension?.toLowerCase() == 'webm' ? 'webm' : 'mp4');
      if (kIsWeb) {
        req.files.add(http.MultipartFile.fromBytes('file', file.bytes!, filename: file.name, contentType: mediaType));
      } else {
        req.files.add(await http.MultipartFile.fromPath('file', file.path!, filename: file.name, contentType: mediaType));
      }
      final stream = await req.send().timeout(const Duration(minutes: 30)), r = await http.Response.fromStream(stream);
      final v = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 201) throw Exception(_apiError(v, r.statusCode));
      if (mounted) setState(() => _message = 'تم رفع الملف بنجاح.');
    } catch (e) { _showError(e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _saving = false); }
    await _loadLevel(_selectedLevelId!);
  }

  Future<void> _meeting() async {
    final id = TextEditingController(text: 'meet-' + DateTime.now().millisecondsSinceEpoch.toString());
    final title = TextEditingController(), url = TextEditingController(), start = TextEditingController(), duration = TextEditingController(text: '60');
    final accepted = await _formDialog('إضافة جلسة Google Meet', [_field(id, 'المعرّف'), _field(title, 'عنوان الجلسة'), _field(url, 'رابط Google Meet'), _field(start, 'موعد البداية ISO 8601'), _field(duration, 'المدة بالدقائق')]);
    if (accepted == true) {
      final u = Uri.tryParse(url.text.trim()), d = DateTime.tryParse(start.text.trim()), m = int.tryParse(duration.text.trim());
      if (!_validId(id.text.trim()) || title.text.trim().isEmpty || u == null || u.scheme != 'https' || u.host != 'meet.google.com' || d == null || m == null || m < 5 || m > 720) {
        _showError('تحقق من الرابط الرسمي والموعد والمدة (5–720 دقيقة).');
      } else {
        await _write('POST', '/levels/' + _selectedLevelId! + '/live-sessions', {'expectedVersion': _level?['version'] ?? 1,
          'session': {'id': id.text.trim(), 'title': {'ar': title.text.trim(), 'en': title.text.trim()}, 'provider': 'google_meet',
            'meetingUrl': u.toString(), 'startsAt': d.toIso8601String(), 'endsAt': d.add(Duration(minutes: m)).toIso8601String(), 'status': 'scheduled'}});
      }
    }
    id.dispose(); title.dispose(); url.dispose(); start.dispose(); duration.dispose();
  }

  Future<void> _publishCourse() async {
    if (!await _confirm(
      'نشر الدورة؟',
      'سيتم طلب نشر الدورة كاملة. يجب أن تكون جميع المستويات والمحتويات مستوفية لشروط الاعتماد، ويتطلب الإجراء صلاحية مدير الأكاديمية.',
    )) return;
    setState(() { _saving = true; _error = null; _message = null; });
    try {
      final r = await http.post(
        _uri(_base + '/publish'),
        headers: {'Authorization': 'Bearer ' + await _token()},
      ).timeout(const Duration(seconds: 30));
      final v = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200 || v is! Map) {
        throw Exception(_apiError(v, r.statusCode));
      }
      if (mounted) {
        setState(() {
          _course = Map<String, dynamic>.from(v);
          _message = 'تم نشر الدورة بنجاح.';
        });
      }
    } catch (e) {
      _showError(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (_selectedLevelId != null) await _loadLevel(_selectedLevelId!);
  }

  Future<void> _approve() async {
    if (_selectedLevelId == null || !await _confirm('اعتماد المستوى؟', 'يتطلب هذا الإجراء صلاحية مدير الأكاديمية.')) return;
    setState(() { _saving = true; _error = null; });
    try {
      final r = await http.post(_uri(_base + '/levels/' + _selectedLevelId! + '/approve'), headers: {'Authorization': 'Bearer ' + await _token()}).timeout(const Duration(seconds: 30));
      final v = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200) throw Exception(_apiError(v, r.statusCode));
      if (mounted) setState(() => _message = 'تم اعتماد المستوى.');
    } catch (e) { _showError(e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _saving = false); }
    await _loadLevel(_selectedLevelId!);
  }

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('استوديو إعداد المحتوى'), actions: [IconButton(tooltip: 'تحديث', onPressed: _saving || _loading || _selectedLevelId == null ? null : () => _loadLevel(_selectedLevelId!), icon: const Icon(Icons.refresh))]),
    body: _loading && _level == null ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(20), children: [
      Text('الدورة: ' + (_localized(_course['title']).isEmpty ? widget.courseId : _localized(_course['title'])), style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      if (_levels.isEmpty) const Text('لا توجد مستويات في هذه الدورة. أضف مستوى أولاً من إدارة الدورة.'),
      for (final level in _levels) Card(child: ListTile(leading: const Icon(Icons.layers_outlined), title: Text(_localized(level['title']).isEmpty ? (level['id'] ?? 'مستوى').toString() : _localized(level['title'])),
        subtitle: Text('الحالة: ' + (level['status'] ?? 'draft').toString() + ' • المراجعة: ' + (level['reviewStatus'] ?? 'needs_review').toString()),
        selected: _selectedLevelId == level['id'], onTap: _saving || _loading ? null : () => _loadLevel(level['id'].toString()))),
      if (_error != null) _notice(_error!, true), if (_message != null) _notice(_message!, false),
      if (_level != null) ...[
        const Divider(height: 28),
        Text(_localized(_level!['title']).isEmpty ? 'المستوى ' + (_selectedLevelId ?? '') : _localized(_level!['title']), style: Theme.of(context).textTheme.headlineSmall),
        Text('الإصدار: ' + (_level!['version'] ?? 1).toString() + ' • الحالة: ' + (_level!['status'] ?? 'draft').toString()),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: _saving ? null : () => _unitDialog(), icon: const Icon(Icons.create_new_folder_outlined), label: const Text('إضافة وحدة')),
          OutlinedButton.icon(onPressed: _saving ? null : _upload, icon: const Icon(Icons.attach_file), label: const Text('رفع PDF أو فيديو')),
          OutlinedButton.icon(onPressed: _saving ? null : _meeting, icon: const Icon(Icons.video_call_outlined), label: const Text('Google Meet')),
          FilledButton.tonalIcon(onPressed: _saving ? null : _approve, icon: const Icon(Icons.verified_outlined), label: const Text('اعتماد المستوى')),
          FilledButton.icon(onPressed: _saving ? null : _publishCourse, icon: const Icon(Icons.publish_outlined), label: const Text('نشر الدورة')),
        ]),
        for (final session in (_level!['liveSessions'] as List? ?? const []).whereType<Map>())
          ListTile(leading: const Icon(Icons.video_call_outlined), title: Text(_localized(session['title'])), subtitle: Text((session['startsAt'] ?? '').toString() + ' → ' + (session['endsAt'] ?? '').toString()),
            trailing: IconButton(tooltip: 'فتح الجلسة', onPressed: () { final u = Uri.tryParse((session['meetingUrl'] ?? '').toString()); if (u != null && u.scheme == 'https' && u.host == 'meet.google.com') launchUrl(u, mode: LaunchMode.externalApplication); }, icon: const Icon(Icons.open_in_new))),
        for (final unit in _maps(_level!['units'])) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text(_localized(unit['title']), style: Theme.of(context).textTheme.titleMedium)),
            IconButton(tooltip: 'تحرير الوحدة', onPressed: _saving ? null : () => _unitDialog(unit: unit), icon: const Icon(Icons.edit_outlined)),
            IconButton(tooltip: 'حذف الوحدة', onPressed: _saving ? null : () => _deleteUnit(unit), icon: const Icon(Icons.delete_outline)),
            IconButton(tooltip: 'إضافة درس', onPressed: _saving ? null : () => _lessonDialog(unit['id'].toString()), icon: const Icon(Icons.add_circle_outline))]),
          for (final lesson in _maps(unit['lessons'])) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.menu_book_outlined), title: Text(_localized(lesson['title'])),
            subtitle: Text('الحالة: ' + (lesson['status'] ?? 'draft').toString() + ' • ' + lesson['id'].toString()),
            trailing: Wrap(spacing: 0, children: [
              IconButton(tooltip: 'إرفاق ملف', onPressed: _saving ? null : () => _upload(unitId: unit['id'].toString(), lessonId: lesson['id'].toString()), icon: const Icon(Icons.attach_file)),
              IconButton(tooltip: 'تحرير الدرس', onPressed: _saving ? null : () => _lessonDialog(unit['id'].toString(), lesson: lesson), icon: const Icon(Icons.edit_outlined)),
              IconButton(tooltip: 'حذف الدرس', onPressed: _saving ? null : () => _deleteLesson(unit['id'].toString(), lesson['id'].toString()), icon: const Icon(Icons.delete_outline)),
            ])),
          if (_maps(unit['lessons']).isEmpty) const Text('لا توجد دروس في هذه الوحدة بعد.'),
        ]))),
        Row(children: [Expanded(child: Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge)), FilledButton.tonalIcon(onPressed: _saving ? null : () => _assessmentDialog(), icon: const Icon(Icons.add), label: const Text('إضافة اختبار'))]),
        for (final a in _maps(_level!['assessments'])) Card(child: ListTile(leading: const Icon(Icons.quiz_outlined), title: Text(_localized(a['title'])),
          subtitle: Text('الأسئلة: ' + _maps(a['questions']).length.toString() + ' • المحاولات: ' + (a['maxAttempts'] ?? 3).toString()),
          trailing: IconButton(tooltip: 'تحرير الاختبار', onPressed: _saving ? null : () => _assessmentDialog(assessment: a), icon: const Icon(Icons.edit_outlined)))),
        if (_saving) const LinearProgressIndicator(),
      ],
    ]),
  ));

  Widget _notice(String text, bool isError) => Card(color: isError ? Theme.of(context).colorScheme.errorContainer : Theme.of(context).colorScheme.secondaryContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(text)));
}
