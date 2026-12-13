import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

/// Form-based level editor: units and lessons without hand-writing full JSON.
class VisualLevelEditorPage extends StatefulWidget {
  const VisualLevelEditorPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;

  @override
  State<VisualLevelEditorPage> createState() => _VisualLevelEditorPageState();
}

class _VisualLevelEditorPageState extends State<VisualLevelEditorPage> {
  final _auth = AuthService();
  final _levelTitle = TextEditingController();
  final List<_UnitDraft> _units = [];
  bool _loading = true;
  bool _saving = false;
  bool _uploadingMedia = false;
  String? _message;
  bool _error = false;
  Map<String, dynamic>? _raw;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _levelTitle.dispose();
    for (final u in _units) {
      u.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول.');
      final path = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}';
      final res = await http.get(Uri.parse(path), headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        throw Exception('تعذر تحميل المستوى (HTTP ${res.statusCode}).');
      }
      final map = Map<String, dynamic>.from(jsonDecode(utf8.decode(res.bodyBytes)) as Map);
      _raw = map;
      for (final previous in _units) {
        previous.dispose();
      }
      _units.clear();
      final t = map['title'];
      _levelTitle.text = t is Map ? (t['ar'] ?? '').toString() : (t ?? '').toString();
      for (final u in (map['units'] as List? ?? const []).whereType<Map>()) {
        final unit = _UnitDraft(
          id: u['id']?.toString() ?? 'unit-${_units.length + 1}',
          title: (u['title'] is Map ? u['title']['ar'] : u['title'])?.toString() ?? '',
          original: Map<String, dynamic>.from(u),
        );
        for (final l in (u['lessons'] as List? ?? const []).whereType<Map>()) {
          final lessonMedia = l['media'] is Map ? l['media'] as Map : const {};
          final videos = (lessonMedia['videos'] as List? ?? const []).whereType<Map>();
          final pdfs = (lessonMedia['pdfs'] as List? ?? const []).whereType<Map>();
          final attachedAssetId = videos.isNotEmpty
              ? videos.first['assetId']?.toString()
              : pdfs.isNotEmpty
                  ? pdfs.first['assetId']?.toString()
                  : null;
          unit.lessons.add(_LessonDraft(
            id: l['id']?.toString() ?? 'lesson-${unit.lessons.length + 1}',
            title: (l['title'] is Map ? l['title']['ar'] : l['title'])?.toString() ?? '',
            mediaId: l['mediaId']?.toString() ?? attachedAssetId ?? '',
            media: Map<String, dynamic>.from(lessonMedia),
            original: Map<String, dynamic>.from(l),
          ));
        }
        _units.add(unit);
      }
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
        _loading = false;
      });
    }
  }

  Map<String, dynamic> _localizedTitle(dynamic existing, String arabic) {
    final previous = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};
    final english = previous['en']?.toString().trim();
    return {
      ...previous,
      'ar': arabic,
      'en': english == null || english.isEmpty ? arabic : english,
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!mounted) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول.');
      final levelTitle = _levelTitle.text.trim();
      if (levelTitle.isEmpty) {
        throw const FormatException('عنوان المستوى مطلوب.');
      }
      final payload = Map<String, dynamic>.from(_raw ?? {});
      payload['id'] = widget.levelId;
      payload['title'] = _localizedTitle(payload['title'], levelTitle);
      final seenUnitIds = <String>{};
      final seenLessonIds = <String>{};
      final unitDocuments = <Map<String, dynamic>>[];
      for (final unit in _units) {
        final unitId = unit.idCtrl.text.trim().isEmpty ? unit.id : unit.idCtrl.text.trim();
        if (unit.titleCtrl.text.trim().isEmpty) {
          throw const FormatException('عنوان كل وحدة مطلوب.');
        }
        if (unitId.isEmpty || !seenUnitIds.add(unitId)) {
          throw const FormatException('رموز الوحدات مطلوبة ويجب ألا تتكرر.');
        }
        final unitDocument = Map<String, dynamic>.from(unit.original)
          ..['id'] = unitId
          ..['title'] = _localizedTitle(unit.original['title'], unit.titleCtrl.text.trim());
        final lessonDocuments = <Map<String, dynamic>>[];
        for (final lesson in unit.lessons) {
          final lessonId = lesson.idCtrl.text.trim().isEmpty ? lesson.id : lesson.idCtrl.text.trim();
          if (lesson.titleCtrl.text.trim().isEmpty) {
            throw const FormatException('عنوان كل درس مطلوب.');
          }
          if (lessonId.isEmpty || !seenLessonIds.add(lessonId)) {
            throw const FormatException('رموز الدروس مطلوبة ويجب ألا تتكرر داخل المستوى.');
          }
          final lessonDocument = Map<String, dynamic>.from(lesson.original)
            ..['id'] = lessonId
            ..['title'] = _localizedTitle(lesson.original['title'], lesson.titleCtrl.text.trim());
          final mediaId = lesson.mediaCtrl.text.trim();
          if (mediaId.isNotEmpty) {
            lessonDocument['mediaId'] = mediaId;
          } else if (lesson.original.containsKey('mediaId')) {
            lessonDocument.remove('mediaId');
          }
          if (lesson.media.isNotEmpty) lessonDocument['media'] = lesson.media;
          lessonDocuments.add(lessonDocument);
        }
        unitDocument['lessons'] = lessonDocuments;
        unitDocuments.add(unitDocument);
      }
      payload['units'] = unitDocuments;

      final path = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}';
      final currentVersion = _raw?['version'];
      final expectedVersion = currentVersion is num
          ? currentVersion.toInt()
          : int.tryParse(currentVersion?.toString() ?? '') ?? 1;
      final res = await http.put(
        Uri.parse(path),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'document': payload,
          'expectedVersion': expectedVersion,
        }),
      ).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200 && res.statusCode != 204) {
        final decoded = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
        final code = decoded is Map ? (decoded['code'] ?? decoded['title'] ?? decoded['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر الحفظ (HTTP ${res.statusCode}).');
      }
      final saved = res.body.isEmpty ? payload : jsonDecode(utf8.decode(res.bodyBytes));
      final savedDocument = saved is Map ? Map<String, dynamic>.from(saved) : payload;
      if (!mounted) return;
      setState(() {
        _message = 'تم حفظ المستوى.';
        _error = false;
        _raw = savedDocument;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool _isPersistedLesson(String lessonId) {
    final units = _raw?['units'];
    if (units is! List) return false;
    for (final unit in units.whereType<Map>()) {
      final lessons = unit['lessons'];
      if (lessons is List &&
          lessons.whereType<Map>().any((item) => item['id']?.toString() == lessonId)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _uploadLessonMedia(_LessonDraft lesson) async {
    if (_uploadingMedia || _saving || !mounted) return;
    final lessonId = lesson.idCtrl.text.trim().isEmpty
        ? lesson.id
        : lesson.idCtrl.text.trim();
    if (!_isPersistedLesson(lessonId)) {
      setState(() {
        _message = 'احفظ المستوى أولاً بعد إضافة الدرس أو تغيير رمزه، ثم ارفع ملفه.';
        _error = true;
      });
      return;
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4', 'webm', 'pdf'],
      withData: true,
    );
    if (result == null || result.files.isEmpty || !mounted) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null || bytes.isEmpty) {
      setState(() {
        _message = 'تعذر قراءة الملف. أعد اختياره.';
        _error = true;
      });
      return;
    }
    final extension = file.extension?.toLowerCase();
    final kind = extension == 'pdf' ? 'pdf' : 'video';
    final contentType = switch (extension) {
      'pdf' => 'application/pdf',
      'mp4' => 'video/mp4',
      'webm' => 'video/webm',
      _ => null,
    };
    if (contentType == null) {
      setState(() {
        _message = 'الصيغ المدعومة: PDF وMP4 وWebM فقط.';
        _error = true;
      });
      return;
    }

    setState(() {
      _uploadingMedia = true;
      _message = 'جارٍ رفع الملف وربطه بالدرس...';
      _error = false;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final expectedVersion = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '');
      if (expectedVersion == null || expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميل المستوى.');
      }
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/media',
      );
      final request = http.MultipartRequest('POST', uri)
        ..headers['Authorization'] = 'Bearer $token'
        ..fields['kind'] = kind
        ..fields['expectedVersion'] = expectedVersion.toString()
        ..fields['lessonId'] = lesson.idCtrl.text.trim().isEmpty
            ? lesson.id
            : lesson.idCtrl.text.trim()
        ..files.add(http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: file.name,
          contentType: MediaType.parse(contentType),
        ));
      final streamed = await request.send().timeout(const Duration(minutes: 3));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode != 201) {
        final decoded = response.body.isEmpty
            ? null
            : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map
            ? (decoded['code'] ?? decoded['title'] ?? decoded['detail'])
            : null;
        throw Exception(code?.toString() ?? 'فشل رفع الملف (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['assetId'] == null) {
        throw const FormatException('الخادم لم يُرجع معرّف الملف.');
      }
      final attachedVersion = decoded['attachedDocumentVersion'];
      if (!mounted) return;
      setState(() {
        final assetId = decoded['assetId'].toString();
        lesson.mediaCtrl.text = assetId;
        final collectionKey = kind == 'pdf' ? 'pdfs' : 'videos';
        final media = lesson.media;
        final collection = media[collectionKey] is List
            ? List<dynamic>.from(media[collectionKey] as List)
            : <dynamic>[];
        collection.removeWhere((item) =>
            item is Map && item['assetId']?.toString() == assetId);
        collection.add({
          'assetId': assetId,
          if (kind == 'video') ...{
            'provider': 'private_storage',
            'streamingOnly': true,
            'watermark': true,
          } else ...{
            'placement': 'lesson_resource',
            'allowDownload': false,
            'watermark': true,
          },
        });
        media['videos'] ??= <dynamic>[];
        media['pdfs'] ??= <dynamic>[];
        media[collectionKey] = collection;
        if (attachedVersion is num && _raw != null) {
          _raw!['version'] = attachedVersion.toInt();
        }
        _message = 'تم رفع الملف وربطه بالدرس بنجاح.';
        _error = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _addLiveSession() async {
    if (_saving || _uploadingMedia || !mounted) return;
    final id = TextEditingController(text: 'live-${DateTime.now().millisecondsSinceEpoch}');
    final title = TextEditingController();
    final meeting = TextEditingController();
    final start = TextEditingController();
    final end = TextEditingController();
    String? errorText;
    final values = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('جدولة جلسة Google Meet'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز الجلسة')),
                    const SizedBox(height: 8),
                    TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان الجلسة')),
                    const SizedBox(height: 8),
                    TextField(
                      controller: meeting,
                      textDirection: TextDirection.ltr,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'رابط Google Meet',
                        hintText: 'https://meet.google.com/xxx-yyyy-zzz',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: start,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'بداية الجلسة (ISO 8601 مع المنطقة الزمنية)',
                        hintText: '2026-12-20T17:00:00+03:00',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: end,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'نهاية الجلسة (ISO 8601 مع المنطقة الزمنية)',
                        hintText: '2026-12-20T18:00:00+03:00',
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 8),
                      Text(errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      'أدخل التوقيت مع إزاحة المنطقة الزمنية لضمان عرضه بشكل صحيح للطلاب.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final sessionId = id.text.trim();
                  final safeSessionId = RegExp(r'^[A-Za-z0-9_-]{1,128}
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  final safeAssessmentId =
                      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id);
                  final otherAssessmentIds =
                      (_raw?['assessments'] as List? ?? const [])
                          .whereType<Map>()
                          .where((item) =>
                              item['id']?.toString() != existing?['id']?.toString())
                          .map((item) => item['id']?.toString())
                          .whereType<String>()
                          .toSet();
                  if (!safeAssessmentId ||
                      title.isEmpty ||
                      otherAssessmentIds.contains(id)) {
                    setDialogState(() => validationError =
                        'رمز الاختبار يجب أن يكون صالحاً وفريداً، والعنوان مطلوب.');
                    return;
                  }
                  final threshold =
                      num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(sessionId);
                  final existingSessionIds = (_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => item['id']?.toString())
                      .whereType<String>()
                      .toSet();
                  final uri = Uri.tryParse(meeting.text.trim());
                  final startText = start.text.trim();
                  final endText = end.text.trim();
                  final hasStartOffset = RegExp(r'(Z|[+-][0-9]{2}:[0-9]{2})
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(startText);
                  final hasEndOffset = RegExp(r'(Z|[+-][0-9]{2}:[0-9]{2})
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(endText);
                  final startAt = DateTime.tryParse(startText);
                  final endAt = DateTime.tryParse(endText);
                  if (!safeSessionId || existingSessionIds.contains(sessionId) || title.text.trim().isEmpty) {
                    setDialogState(() => errorText = 'رمز الجلسة يجب أن يكون صالحاً وفريداً، والعنوان مطلوب.');
                    return;
                  }
                  if (uri == null || uri.scheme != 'https' || uri.host.toLowerCase() != 'meet.google.com' || uri.userInfo.isNotEmpty) {
                    setDialogState(() => errorText = 'استخدم رابط HTTPS صالحاً من meet.google.com.');
                    return;
                  }
                  if (!hasStartOffset || !hasEndOffset || startAt == null || endAt == null || !endAt.isAfter(startAt)) {
                    setDialogState(() => errorText = 'أدخل تاريخين بصيغة ISO 8601 مع المنطقة الزمنية، ويجب أن تكون النهاية بعد البداية.');
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(id);
                  final otherAssessmentIds = (_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .where((item) => item['id']?.toString() != existing?['id']?.toString())
                      .map((item) => item['id']?.toString())
                      .whereType<String>()
                      .toSet();
                  if (!safeAssessmentId || title.isEmpty || otherAssessmentIds.contains(id)) {
                    setDialogState(() => validationError = 'رمز الاختبار يجب أن يكون صالحاً وفريداً، والعنوان مطلوب.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(sessionId);
                  final existingSessionIds = (_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => item['id']?.toString())
                      .whereType<String>()
                      .toSet();
                  final uri = Uri.tryParse(meeting.text.trim());
                  final startText = start.text.trim();
                  final endText = end.text.trim();
                  final hasStartOffset = RegExp(r'(Z|[+-][0-9]{2}:[0-9]{2})
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(startText);
                  final hasEndOffset = RegExp(r'(Z|[+-][0-9]{2}:[0-9]{2})
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
).hasMatch(endText);
                  final startAt = DateTime.tryParse(startText);
                  final endAt = DateTime.tryParse(endText);
                  if (!safeSessionId || existingSessionIds.contains(sessionId) || title.text.trim().isEmpty) {
                    setDialogState(() => errorText = 'رمز الجلسة يجب أن يكون صالحاً وفريداً، والعنوان مطلوب.');
                    return;
                  }
                  if (uri == null || uri.scheme != 'https' || uri.host.toLowerCase() != 'meet.google.com' || uri.userInfo.isNotEmpty) {
                    setDialogState(() => errorText = 'استخدم رابط HTTPS صالحاً من meet.google.com.');
                    return;
                  }
                  if (!hasStartOffset || !hasEndOffset || startAt == null || endAt == null || !endAt.isAfter(startAt)) {
                    setDialogState(() => errorText = 'أدخل تاريخين بصيغة ISO 8601 مع المنطقة الزمنية، ويجب أن تكون النهاية بعد البداية.');
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('جدولة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (values != true || !mounted) {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final response = await http.post(
        uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(),
            'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] ?? body['detail'] : null;
        final message = switch (code?.toString()) {
          'invalid_google_meet_url' => 'رابط Google Meet غير صالح.',
          'invalid_live_session_time' => 'توقيت الجلسة غير صالح.',
          'live_session_title_required' => 'عنوان الجلسة مطلوب.',
          'live_session_id_exists' => 'رمز الجلسة مستخدم مسبقاً.',
          'version_conflict' => 'تغير المستوى منذ تحميله؛ أعد تحميله ثم حاول مجدداً.',
          _ => 'تعذرت جدولة الجلسة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.';
        _error = false;
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
    }
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(text: existing?['id']?.toString() ?? ('question-' + DateTime.now().microsecondsSinceEpoch.toString()));
    final promptValue = existing?['prompt'];
    final prompt = TextEditingController(
      text: promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '').toString() : promptValue?.toString() ?? '',
    );
    final points = TextEditingController(text: existing?['points']?.toString() ?? '1');
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {'single_choice', 'multiple_choice', 'short_answer', 'true_false'}.contains(typeValue) ? typeValue : 'single_choice';
    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([{'id': 'option_a', 'text': 'الخيار الأول'}, {'id': 'option_b', 'text': 'الخيار الثاني'}]);
    }
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
        (existing?['correctOptionId'] == null ? const [] : [existing?['correctOptionId']]))
        .map((v) => v.toString()).join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const []).map((v) => v.toString()).join('\n'),
    );
    final optionLines = TextEditingController(
      text: options.map((o) => (o['id'] ?? '').toString() + '|' + (o['text'] ?? o['label'] ?? '').toString()).join('\n'),
    );
    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: prompt, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'نص السؤال', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: type,
                    decoration: const InputDecoration(labelText: 'نوع السؤال', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد — إجابة واحدة')),
                      DropdownMenuItem(value: 'multiple_choice', child: Text('اختيارات متعددة — أكثر من إجابة')),
                      DropdownMenuItem(value: 'true_false', child: Text('صح أو خطأ')),
                      DropdownMenuItem(value: 'short_answer', child: Text('إجابة نصية قصيرة')),
                    ],
                    onChanged: (value) => setDialogState(() {
                      type = value ?? 'single_choice';
                      if (type == 'true_false') {
                        optionLines.text = 'true|صح\nfalse|خطأ';
                        optionIds.text = 'true';
                      } else if (type != 'short_answer' && optionLines.text.trim().isEmpty) {
                        optionLines.text = 'option_a|الخيار الأول\noption_b|الخيار الثاني';
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: points, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'الدرجة', border: OutlineInputBorder())),
                  if (type != 'short_answer') ...[
                    const SizedBox(height: 10),
                    TextField(controller: optionLines, minLines: 4, maxLines: 8, decoration: const InputDecoration(
                      labelText: 'الخيارات — سطر لكل خيار: الرمز|نص الخيار',
                      helperText: 'مثال: option_a|الإجابة الأولى',
                      border: OutlineInputBorder(),
                    )),
                    const SizedBox(height: 10),
                    TextField(controller: optionIds, decoration: InputDecoration(
                      labelText: type == 'single_choice' || type == 'true_false' ? 'رمز الإجابة الصحيحة' : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                      helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                      border: const OutlineInputBorder(),
                    )),
                  ] else ...[
                    const SizedBox(height: 10),
                    TextField(controller: correctTexts, minLines: 2, maxLines: 5, decoration: const InputDecoration(
                      labelText: 'الإجابات النصية المقبولة',
                      helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                      border: OutlineInputBorder(),
                    )),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final questionId = id.text.trim();
                  final questionPrompt = prompt.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId = questionId.isNotEmpty && questionId.length <= 80 &&
                      ((questionId.codeUnitAt(0) >= 48 && questionId.codeUnitAt(0) <= 57) ||
                       (questionId.codeUnitAt(0) >= 65 && questionId.codeUnitAt(0) <= 90) ||
                       (questionId.codeUnitAt(0) >= 97 && questionId.codeUnitAt(0) <= 122)) &&
                      questionId.codeUnits.every((unit) =>
                        (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                        (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                  if (!safeQuestionId || questionPrompt.isEmpty || score == null || score <= 0) {
                    setDialogState(() => error = 'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً ودرجة أكبر من صفر.');
                    return;
                  }
                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': _localizedTitle(existing?['prompt'], questionPrompt),
                    'type': type,
                    'points': score,
                  };
                  if (type == 'short_answer') {
                    final accepted = correctTexts.text.split('\n').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error = 'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    final parsed = <Map<String, dynamic>>[];
                    final seen = <String>{};
                    for (final line in optionLines.text.split('\n')) {
                      if (line.trim().isEmpty) continue;
                      final separator = line.indexOf('|');
                      if (separator <= 0 || separator == line.length - 1) {
                        setDialogState(() => error = 'صيغة الخيار غير صحيحة. استخدم الرمز|نص الخيار.');
                        return;
                      }
                      final optionId = line.substring(0, separator).trim();
                      final optionText = line.substring(separator + 1).trim();
                      final safeId = optionId.isNotEmpty && optionId.length <= 80 &&
                          optionId.codeUnits.every((unit) =>
                            (unit >= 48 && unit <= 57) || (unit >= 65 && unit <= 90) ||
                            (unit >= 97 && unit <= 122) || unit == 45 || unit == 95);
                      if (!safeId || optionText.isEmpty || !seen.add(optionId)) {
                        setDialogState(() => error = 'رموز الخيارات يجب أن تكون صالحة وفريدة، والنص غير فارغ.');
                        return;
                      }
                      parsed.add({'id': optionId, 'text': optionText});
                    }
                    final correct = optionIds.text.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toSet();
                    if (parsed.length < 2 || correct.isEmpty || correct.any((v) => !seen.contains(v))) {
                      setDialogState(() => error = 'أدخل خيارين على الأقل وحدد إجابة صحيحة من بينها.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error = 'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (parsed.length != 2 ||
                         !seen.contains('true') ||
                         !seen.contains('false') ||
                         correct.length != 1)) {
                      setDialogState(() => error = 'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }
                    question.remove('correctTextAnswers');
                    question['options'] = parsed;
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    if (type == 'single_choice' || type == 'true_false') {
                      question['correctOptionId'] = correct.first;
                    } else {
                      question['correctOptionIds'] = correct.toList();
                    }
                  }
                  Navigator.pop(dialogContext, question);
                },
                child: const Text('حفظ السؤال'),
              ),
            ],
          ),
        ),
      ),
    );
    id.dispose();
    prompt.dispose();
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
    optionLines.dispose();
    return result;
  }

  Future<void> _editAssessment({Map<String, dynamic>? existing}) async {
    final idController = TextEditingController(
      text: existing?['id']?.toString() ?? '',
    );
    final titleController = TextEditingController(
      text: existing?['title'] is Map
          ? (existing?['title']['ar'] ?? '').toString()
          : existing?['title']?.toString() ?? '',
    );
    final thresholdController = TextEditingController(
      text: existing?['passThresholdPercent']?.toString() ?? '70',
    );
    final draftQuestions = (existing?['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    String? validationError;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إنشاء اختبار' : 'تحرير الاختبار'),
            content: SizedBox(
              width: 640,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: thresholdController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'نسبة النجاح المطلوبة (%)',
                        helperText: 'قيمة من 0 إلى 100؛ القيمة الافتراضية 70%.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: Text('الأسئلة: ' + draftQuestions.length.toString(), style: Theme.of(context).textTheme.titleMedium)),
                      TextButton.icon(onPressed: () async {
                        final question = await _editQuestionDialog();
                        if (question != null) setDialogState(() => draftQuestions.add(question));
                      }, icon: const Icon(Icons.add), label: const Text('إضافة سؤال')),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      final promptText = promptValue is Map ? (promptValue['ar'] ?? promptValue['en'] ?? '') : promptValue;
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(typeLabel + ' • ' + (question['points'] ?? 1).toString() + ' درجة • ' + question['id'].toString()),
                        trailing: Wrap(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'رفع السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_upward),
                            onPressed: index == 0 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index - 1, item);
                            }),
                          ),
                          IconButton(
                            tooltip: 'خفض السؤال',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.arrow_downward),
                            onPressed: index == draftQuestions.length - 1 ? null : () => setDialogState(() {
                              final item = draftQuestions.removeAt(index);
                              draftQuestions.insert(index + 1, item);
                            }),
                          ),
                          IconButton(tooltip: 'تحرير السؤال', icon: const Icon(Icons.edit_outlined), onPressed: () async {
                            final updated = await _editQuestionDialog(existing: question);
                            if (updated != null) setDialogState(() => draftQuestions[index] = updated);
                          }),
                          IconButton(tooltip: 'حذف السؤال', icon: const Icon(Icons.delete_outline), onPressed: () => setDialogState(() => draftQuestions.removeAt(index))),
                        ]),
                      ));
                    }),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final id = idController.text.trim();
                  final title = titleController.text.trim();
                  if (id.isEmpty || title.isEmpty) {
                    setDialogState(() => validationError = 'رمز الاختبار وعنوانه مطلوبان.');
                    return;
                  }
                  final threshold = num.tryParse(thresholdController.text.trim());
                  if (threshold == null || threshold < 0 || threshold > 100) {
                    setDialogState(() => validationError = 'نسبة النجاح يجب أن تكون بين 0 و100.');
                    return;
                  }
                  try {
                    if (draftQuestions.isEmpty) throw const FormatException('أضف سؤالاً واحداً على الأقل.');
                    final ids = draftQuestions.map((q) => q['id'].toString()).toSet();
                    if (ids.length != draftQuestions.length) throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    final questions = List<Map<String, dynamic>>.from(draftQuestions);
                    if (ids.length != questions.length) {
                      throw const FormatException('رموز الأسئلة يجب ألا تتكرر.');
                    }
                    Navigator.pop(dialogContext, {
                      ...?existing,
                      'id': id,
                      'documentType': 'assessment',
                      'title': _localizedTitle(existing?['title'], title),
                      'questions': questions,
                      'passThresholdPercent': threshold,
                    });
                  } on FormatException catch (error) {
                    setDialogState(() => validationError = error.message);
                  }
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    thresholdController.dispose();
    if (result == null || !mounted) return;

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final isNew = existing == null;
      final levelVersionValue = _raw?['version'];
      final expectedVersion = isNew
          ? (levelVersionValue is num
              ? levelVersionValue.toInt()
              : int.tryParse(levelVersionValue?.toString() ?? '') ?? 0)
          : ((existing?['version'] is num)
              ? (existing?['version'] as num).toInt()
              : int.tryParse(existing?['version']?.toString() ?? '') ?? 1);
      if (expectedVersion < 1) {
        throw const FormatException('إصدار المستوى غير صالح. أعد تحميله ثم حاول مجدداً.');
      }
      final base = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
          '/courses/${Uri.encodeComponent(widget.courseId)}'
          '/levels/${Uri.encodeComponent(widget.levelId)}';
      final uri = Uri.parse(isNew ? '$base/assessments' : '$base/assessments/${Uri.encodeComponent(result['id'].toString())}');
      final response = isNew
          ? await http.post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'assessment': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20))
          : await http.put(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'document': result,
                'expectedVersion': expectedVersion,
              }),
            ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        final body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? (body['code'] ?? body['title'] ?? body['detail']) : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الاختبار (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = isNew ? 'تم إنشاء الاختبار.' : 'تم تحديث الاختبار.';
        _error = false;
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  String _newDocumentId(String prefix, Iterable<String> existingIds) {
    final used = existingIds.toSet();
    var candidate = '';
    do {
      candidate = '$prefix-${DateTime.now().microsecondsSinceEpoch}';
    } while (used.contains(candidate));
    return candidate;
  }

  void _addUnit() {
    final existingIds = _units.map((unit) => unit.idCtrl.text.trim());
    setState(() {
      _units.add(_UnitDraft(
        id: _newDocumentId('unit', existingIds),
        title: 'وحدة جديدة',
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(icon: const Icon(Icons.refresh), onPressed: _loading ? null : _load),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (var i = 0; i < _units.length; i++) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _units[i].dispose();
                                    _units.removeAt(i);
                                  }),
                                ),
                              ],
                            ),
                            TextField(
                              controller: _units[i].idCtrl,
                              decoration: const InputDecoration(labelText: 'رمز الوحدة'),
                            ),
                            const SizedBox(height: 8),
                            for (var j = 0; j < _units[i].lessons.length; j++)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: TextField(
                                  controller: _units[i].lessons[j].titleCtrl,
                                  decoration: const InputDecoration(labelText: 'عنوان الدرس'),
                                ),
                                subtitle: TextField(
                                  controller: _units[i].lessons[j].mediaCtrl,
                                  decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'رفع فيديو أو PDF وربطه بالدرس',
                                      icon: _uploadingMedia
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(strokeWidth: 2),
                                            )
                                          : const Icon(Icons.upload_file),
                                      onPressed: _uploadingMedia || _saving
                                          ? null
                                          : () => _uploadLessonMedia(_units[i].lessons[j]),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.close),
                                      onPressed: _uploadingMedia ? null : () => setState(() {
                                        _units[i].lessons[j].dispose();
                                        _units[i].lessons.removeAt(j);
                                      }),
                                    ),
                                  ],
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                _units[i].lessons.add(_LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                ));
                              }),
                              icon: const Icon(Icons.add),
                              label: const Text('درس'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'الاختبارات والتقييمات',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia
                            ? null
                            : () => _editAssessment(),
                        icon: const Icon(Icons.add),
                        label: const Text('اختبار'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['assessments'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((assessment) {
                    final title = assessment['title'] is Map
                        ? (assessment['title']['ar'] ?? assessment['title']['en'] ?? assessment['id'])
                        : (assessment['title'] ?? assessment['id']);
                    final count = (assessment['questions'] as List? ?? const []).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(title?.toString() ?? 'اختبار'),
                        subtitle: Text('${assessment['id']} • $count سؤال'),
                        trailing: IconButton(
                          tooltip: 'تحرير الاختبار والأسئلة',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: _saving || _uploadingMedia
                              ? null
                              : () => _editAssessment(existing: assessment),
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _saving || _uploadingMedia ? null : _addLiveSession,
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('جدولة جلسة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...((_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((item) => Map<String, dynamic>.from(item))
                      .map((session) {
                    final sessionTitle = session['title'] is Map
                        ? session['title']['ar'] ?? session['title']['en'] ?? session['id']
                        : session['title'] ?? session['id'];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.video_call_outlined),
                        title: Text(sessionTitle?.toString() ?? 'جلسة مباشرة'),
                        subtitle: Text(
                          '${session['startsAt'] ?? ''} • ${session['status'] ?? 'scheduled'}',
                        ),
                        trailing: IconButton(
                          tooltip: 'نسخ رابط الاجتماع',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            final url = session['meetingUrl']?.toString() ?? '';
                            if (url.isNotEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: SelectableText(url)),
                              );
                            }
                          },
                        ),
                      ),
                    );
                  })),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}

class _UnitDraft {
  _UnitDraft({required this.id, required String title, Map<String, dynamic> original = const {}})
      : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final l in lessons) {
      l.dispose();
    }
  }
}

class _LessonDraft {
  _LessonDraft({
    required this.id,
    required String title,
    String mediaId = '',
    Map<String, dynamic> media = const {},
    Map<String, dynamic> original = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
  }
}
