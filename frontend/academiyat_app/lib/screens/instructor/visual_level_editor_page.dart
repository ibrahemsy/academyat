import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import '../../core/api_config.dart';
import '../../core/course_locale_profile.dart';
import '../../services/auth_service.dart';
import 'lesson_blocks_editor.dart';

/// Form-based level editor: units and lessons without hand-writing full JSON.
typedef VisualLevelLoader = Future<Map<String, dynamic>> Function();
typedef VisualLevelSaver = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> document,
  int expectedVersion,
);

class VisualLevelEditorPage extends StatefulWidget {
  const VisualLevelEditorPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.canManageLiveSessions = false,
    this.loadLevel,
    this.saveLevel,
    this.locales = const ['ar', 'tr', 'en'],
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final bool canManageLiveSessions;
  final VisualLevelLoader? loadLevel;
  final VisualLevelSaver? saveLevel;
  final List<String> locales;

  @override
  State<VisualLevelEditorPage> createState() => _VisualLevelEditorPageState();
}

class _VisualLevelEditorPageState extends State<VisualLevelEditorPage> {
  static const Duration _autosaveDelay = Duration(milliseconds: 1800);

  final _auth = AuthService();
  final _levelTitle = TextEditingController();
  final Map<String, TextEditingController> _levelLocalizedTitleControllers = {};
  final List<_UnitDraft> _units = [];
  bool _loading = true;
  bool _saving = false;
  bool _uploadingMedia = false;
  String? _message;
  bool _error = false;
  Map<String, dynamic>? _raw;
  Timer? _autosaveTimer;
  bool _autosaveDirty = false;
  bool _autosavePending = false;
  int _editRevision = 0;

  @override
  void initState() {
    super.initState();
    _levelTitle.addListener(_scheduleAutosave);
    _load();
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _levelTitle.removeListener(_scheduleAutosave);
    _levelTitle.dispose();
    for (final controller in _levelLocalizedTitleControllers.values) {
      controller.dispose();
    }
    for (final u in _units) {
      u.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || _saving || _uploadingMedia) return;
    if (_autosaveDirty && _raw != null) {
      _autosaveTimer?.cancel();
      await _save();
      if (!mounted || _autosaveDirty) return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      late final Map<String, dynamic> map;
      if (widget.loadLevel != null) {
        // Injectable loader enables deterministic widget tests without a backend.
        map = await widget.loadLevel!();
      } else {
        final token = await _auth.ensureAccessToken();
        if (token == null) throw Exception('سجّل الدخول.');
        final path = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}';
        final res = await http.get(
          Uri.parse(path),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));
        if (res.statusCode != 200) {
          throw Exception('تعذر تحميل المستوى (HTTP ${res.statusCode}).');
        }
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        if (decoded is! Map) throw const FormatException('صيغة المستوى غير صحيحة.');
        map = Map<String, dynamic>.from(decoded);
      }
      // Do not mutate disposed controllers or draft objects when a slow load
      // completes after the editor has been closed.
      if (!mounted) return;
      _raw = map;
      for (final previous in _units) {
        previous.dispose();
      }
      _units.clear();
      for (final controller in _levelLocalizedTitleControllers.values) {
        controller.dispose();
      }
      _levelLocalizedTitleControllers
        ..clear()
        ..addAll(_localizedTitleControllers(map['title']));
      final t = map['title'];
      _levelTitle.text = localizedCourseValue(
        t,
        _activeEditorLocales,
        fallback: widget.levelId,
      );
      for (final u in (map['units'] as List? ?? const []).whereType<Map>()) {
        final unit = _UnitDraft(
          id: u['id']?.toString() ?? 'unit-${_units.length + 1}',
          title: localizedCourseValue(
            u['title'],
            _activeEditorLocales,
            fallback: u['id']?.toString() ?? '',
          ),
          original: Map<String, dynamic>.from(u),
          localizedTitleCtrls: _localizedTitleControllers(u['title']),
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
          final lessonContent = l['content'] is Map
              ? Map<String, dynamic>.from(l['content'] as Map)
              : <String, dynamic>{};
          final lessonBlocks = (lessonContent['blocks'] as List? ?? const [])
              .whereType<Map>()
              .map((block) => Map<String, dynamic>.from(block))
              .toList();
          unit.lessons.add(_LessonDraft(
            id: l['id']?.toString() ?? 'lesson-${unit.lessons.length + 1}',
            title: localizedCourseValue(
              l['title'],
              _activeEditorLocales,
              fallback: l['id']?.toString() ?? '',
            ),
            mediaId: l['mediaId']?.toString() ?? attachedAssetId ?? '',
            media: Map<String, dynamic>.from(lessonMedia),
            blocks: lessonBlocks,
            original: Map<String, dynamic>.from(l),
            localizedTitleCtrls: _localizedTitleControllers(l['title']),
          ));
        }
        _units.add(unit);
      }
      for (final controller in _levelLocalizedTitleControllers.values) {
        _watchController(controller);
      }
      for (final unit in _units) {
        _watchUnit(unit);
      }
      _autosaveDirty = false;
      _autosavePending = false;
      _autosaveTimer?.cancel();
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

  void _watchController(TextEditingController controller) {
    controller.addListener(_scheduleAutosave);
  }

  void _watchUnit(_UnitDraft unit) {
    _watchController(unit.idCtrl);
    _watchController(unit.titleCtrl);
    for (final controller in unit.localizedTitleCtrls.values) {
      _watchController(controller);
    }
    for (final lesson in unit.lessons) {
      _watchLesson(lesson);
    }
  }

  void _watchLesson(_LessonDraft lesson) {
    _watchController(lesson.idCtrl);
    _watchController(lesson.titleCtrl);
    _watchController(lesson.mediaCtrl);
    _watchController(lesson.blocksCtrl);
    for (final controller in lesson.localizedTitleCtrls.values) {
      _watchController(controller);
    }
  }

  void _scheduleAutosave() {
    if (!mounted || _loading || _raw == null) return;
    _editRevision++;
    _autosaveDirty = true;
    _autosaveTimer?.cancel();
    if (!_saving && !_uploadingMedia) {
      setState(() {
        _message = 'تغييرات غير محفوظة؛ سيتم حفظها تلقائياً بعد التوقف عن الكتابة.';
        _error = false;
      });
    }
    _armAutosaveTimer();
  }

  void _armAutosaveTimer() {
    _autosaveTimer?.cancel();
    if (!mounted || !_autosaveDirty) return;
    _autosaveTimer = Timer(_autosaveDelay, () {
      if (!mounted || !_autosaveDirty) return;
      if (_saving || _uploadingMedia) {
        _autosavePending = true;
        return;
      }
      _save(automatic: true);
    });
  }

  Map<String, dynamic> _localizedTitle(dynamic existing, String title) {
    final previous = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};
    final primaryLocale = _activeEditorLocales.first;
    final matchingKey = previous.keys.cast<String>().firstWhere(
          (key) => key.toLowerCase() == primaryLocale.toLowerCase(),
          orElse: () => primaryLocale,
        );
    previous[matchingKey] = title;
    return previous;
  }

  Map<String, TextEditingController> _localizedTitleControllers(
    dynamic existing,
  ) => {
        for (final locale in _activeEditorLocales.skip(1))
          locale: TextEditingController(
            text: localizedCourseValue(existing, [locale], fallback: ''),
          ),
      };

  Map<String, dynamic> _localizedTitleWithControllers(
    dynamic existing,
    String primaryTitle,
    Map<String, TextEditingController> translations,
  ) {
    final result = existing is Map
        ? Map<String, dynamic>.from(existing)
        : <String, dynamic>{};

    void writeLocale(String locale, String value, {bool removeWhenEmpty = false}) {
      final matchingKey = result.keys.cast<String>().firstWhere(
            (key) => key.toLowerCase() == locale.toLowerCase(),
            orElse: () => locale,
          );
      final normalized = value.trim();
      if (normalized.isEmpty && removeWhenEmpty) {
        result.removeWhere((key, _) => key.toLowerCase() == locale.toLowerCase());
      } else {
        result[matchingKey] = normalized;
      }
    }

    writeLocale(_activeEditorLocales.first, primaryTitle);
    for (final entry in translations.entries) {
      writeLocale(entry.key, entry.value.text, removeWhenEmpty: true);
    }
    return result;
  }

  Future<void> _reviewContent(String documentType, String documentId, String decision) async {
    if (!widget.canManageLiveSessions || _saving || _uploadingMedia) return;
    if (_autosaveDirty) {
      await _save();
      if (!mounted || _autosaveDirty) return;
    }
    String? notes;
    if (decision == 'reject') {
      final controller = TextEditingController();
      notes = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('سبب رفض المحتوى'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'سبب الرفض (مطلوب)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final value = controller.text.trim();
                if (value.isEmpty) return;
                Navigator.pop(dialogContext, value);
              },
              child: const Text('تأكيد الرفض'),
            ),
          ],
        ),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await WidgetsBinding.instance.endOfFrame;
      controller.dispose();
      if (notes == null || notes.trim().isEmpty) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('اعتماد المحتوى'),
          content: const Text('سيصبح هذا المحتوى متاحاً للطلاب بعد اعتماد الدورة ونشرها.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('اعتماد'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول.');
      final version = _raw?['version'];
      final expectedVersion = version is num
          ? version.toInt()
          : int.tryParse(version?.toString() ?? '') ?? 1;
      final path = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}/content/${Uri.encodeComponent(documentType)}/${Uri.encodeComponent(documentId)}/review';
      final response = await http.post(
        Uri.parse(path),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'decision': decision,
          'notes': notes,
          'expectedVersion': expectedVersion,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        final body = utf8.decode(response.bodyBytes);
        throw Exception('تعذرت مراجعة المحتوى (HTTP ${response.statusCode}): $body');
      }
      await _load();
      if (!mounted) return;
      setState(() {
        _message = decision == 'approve' ? 'تم اعتماد المحتوى.' : 'تم رفض المحتوى وإعادته للمراجعة.';
        _error = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    }
  }

  bool _canReviewDocument(Map document, {bool level = false}) {
    if (!widget.canManageLiveSessions) return false;
    final status = document['status']?.toString();
    final provenance = document['provenance'];
    final reviewStatus = level && provenance is Map
        ? provenance['reviewStatus']?.toString() ?? document['reviewStatus']?.toString()
        : document['reviewStatus']?.toString();
    return (status == 'draft' || status == 'review') &&
        (reviewStatus == 'needs_review' || reviewStatus == 'in_review' || reviewStatus == 'rejected');
  }

  Future<void> _save({bool automatic = false}) async {
    if (_saving || _uploadingMedia) {
      if (automatic) _autosavePending = true;
      return;
    }
    if (!mounted || (automatic && !_autosaveDirty)) return;
    _autosaveTimer?.cancel();
    final revisionAtStart = _editRevision;
    var saveSucceeded = false;
    setState(() {
      _saving = true;
      _message = automatic ? 'جارٍ حفظ المسودة تلقائياً...' : null;
      _error = false;
    });
    try {
      final token = widget.saveLevel == null
          ? await _auth.ensureAccessToken()
          : null;
      if (widget.saveLevel == null && (token == null || token.isEmpty)) {
        throw Exception('سجّل الدخول.');
      }
      final levelTitle = _levelTitle.text.trim();
      if (levelTitle.isEmpty) {
        throw const FormatException('عنوان المستوى مطلوب.');
      }
      final payload = Map<String, dynamic>.from(_raw ?? {});
      payload['id'] = widget.levelId;
      payload['title'] = _localizedTitleWithControllers(
        payload['title'], levelTitle, _levelLocalizedTitleControllers,
      );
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
          ..['title'] = _localizedTitleWithControllers(
            unit.original['title'], unit.titleCtrl.text.trim(), unit.localizedTitleCtrls,
          );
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
            ..['title'] = _localizedTitleWithControllers(
              lesson.original['title'], lesson.titleCtrl.text.trim(), lesson.localizedTitleCtrls,
            );
          final mediaId = lesson.mediaCtrl.text.trim();
          if (mediaId.isNotEmpty) {
            lessonDocument['mediaId'] = mediaId;
          } else if (lesson.original.containsKey('mediaId')) {
            lessonDocument.remove('mediaId');
          }
          if (lesson.media.isNotEmpty) lessonDocument['media'] = lesson.media;
          final rawBlocks = lesson.blocksCtrl.text.trim();
          if (rawBlocks.isNotEmpty) {
            final decodedBlocks = jsonDecode(rawBlocks);
            if (decodedBlocks is! List ||
                decodedBlocks.any((block) => block is! Map || block['type'] is! String)) {
              throw FormatException('يجب أن تكون كتل الدرس قائمة JSON، ولكل كتلة type صالح.');
            }
            final lessonContent = lessonDocument['content'] is Map
                ? Map<String, dynamic>.from(lessonDocument['content'] as Map)
                : <String, dynamic>{};
            lessonContent['blocks'] = decodedBlocks
                .map((block) => Map<String, dynamic>.from(block as Map))
                .toList();
            lessonDocument['content'] = lessonContent;
          }
          lessonDocuments.add(lessonDocument);
        }
        unitDocument['lessons'] = lessonDocuments;
        unitDocuments.add(unitDocument);
      }
      payload['units'] = unitDocuments;

      final currentVersion = _raw?['version'];
      final expectedVersion = currentVersion is num
          ? currentVersion.toInt()
          : int.tryParse(currentVersion?.toString() ?? '') ?? 1;
      late final Map<String, dynamic> savedDocument;
      if (widget.saveLevel != null) {
        savedDocument = await widget.saveLevel!(payload, expectedVersion);
      } else {
        final path = '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}';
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
        savedDocument = saved is Map ? Map<String, dynamic>.from(saved) : payload;
      }
      if (!mounted) return;
      setState(() {
        _message = automatic ? 'تم حفظ التغييرات تلقائياً.' : 'تم حفظ المستوى.';
        _error = false;
        _raw = savedDocument;
        _autosaveDirty = _editRevision != revisionAtStart;
      });
      saveSucceeded = true;
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
        _autosaveDirty = true;
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (_autosavePending || _editRevision != revisionAtStart) {
          _autosavePending = false;
          if (_autosaveDirty) _armAutosaveTimer();
        } else if (saveSucceeded) {
          _autosaveDirty = false;
        }
      }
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

  void _appendLessonBlock(_LessonDraft lesson, String type) {
    final current = jsonDecode(lesson.blocksCtrl.text.isEmpty ? '[]' : lesson.blocksCtrl.text);
    if (current is! List) {
      setState(() {
        _message = 'قائمة كتل الدرس غير صالحة. أصلح JSON قبل إضافة كتلة.';
        _error = true;
      });
      return;
    }
    final id = 'block-${DateTime.now().microsecondsSinceEpoch}';
    final Map<String, dynamic> block = switch (type) {
      'text' => {'id': id, 'type': 'text', 'text': {'ar': '', 'en': ''}},
      'rich_text' => {'id': id, 'type': 'rich_text', 'text': {'ar': '', 'en': ''}},
      'heading' => {'id': id, 'type': 'heading', 'text': {'ar': '', 'en': ''}},
      'quote' => {'id': id, 'type': 'quote', 'text': {'ar': '', 'en': ''}},
      'image' => {'id': id, 'type': 'image', 'assetId': '', 'altText': {'ar': '', 'en': ''}},
      'diagram' => {'id': id, 'type': 'diagram', 'assetId': '', 'altText': {'ar': '', 'en': ''}},
      'flashcards' => {'id': id, 'type': 'flashcards', 'assetIds': <String>[]},
      'audio' => {'id': id, 'type': 'audio', 'assetId': '', 'targetLocale': ''},
      'audio_text' => {
          'id': id, 'type': 'audio_text', 'audioAssetId': '',
          'targetLocale': '', 'segments': <Map<String, dynamic>>[]
        },
      'video' => {'id': id, 'type': 'video', 'assetId': ''},
      'pdf' => {'id': id, 'type': 'pdf', 'assetId': ''},
      'file' => {'id': id, 'type': 'file', 'assetId': ''},
      'dialogue' => {'id': id, 'type': 'dialogue', 'turns': <Map<String, dynamic>>[]},
      'vocabulary_card' => {'id': id, 'type': 'vocabulary_card', 'conceptId': ''},
      'code' => {'id': id, 'type': 'code', 'language': '', 'code': ''},
      'formula' => {'id': id, 'type': 'formula', 'expression': ''},
      'table' => {'id': id, 'type': 'table', 'columns': <Map<String, dynamic>>[], 'rows': <List<dynamic>>[]},
      'spreadsheet_exercise' => {
          'id': id, 'type': 'spreadsheet_exercise', 'workbookAssetId': '',
          'taskSteps': <Map<String, dynamic>>[]
        },
      'code_exercise' => {'id': id, 'type': 'code_exercise', 'taskSteps': <Map<String, dynamic>>[]},
      'interactive_activity' => {'id': id, 'type': 'interactive_activity', 'activityKind': '', 'configuration': <String, dynamic>{}},
      'quiz_ref' => {'id': id, 'type': 'quiz_ref', 'assessmentId': ''},
      'callout' => {'id': id, 'type': 'callout', 'calloutTone': 'info', 'text': {'ar': '', 'en': ''}},
      _ => {'id': id, 'type': 'text', 'text': {'ar': '', 'en': ''}},
    };
    current.add(block);
    lesson.blocksCtrl.text = const JsonEncoder.withIndent('  ').convert(current);
    setState(() {
      _message = 'أُضيفت كتلة $type. اربط assetId أو conceptId بالمعرّف المناسب، ثم احفظ المستوى.';
      _error = false;
    });
  }

  int _lessonBlockCount(_LessonDraft lesson) {
    try {
      final parsed = jsonDecode(lesson.blocksCtrl.text);
      return parsed is List ? parsed.length : 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _uploadLessonMedia(_LessonDraft lesson) async {
    if (_uploadingMedia || _saving || !mounted) return;
    if (_autosaveDirty) {
      await _save();
      if (!mounted || _autosaveDirty) return;
    }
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
      if (mounted) {
        setState(() => _uploadingMedia = false);
        if (_autosavePending || _autosaveDirty) {
          _autosavePending = false;
          _armAutosaveTimer();
        }
      }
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
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز الجلسة')),
                  const SizedBox(height: 8),
                  TextField(controller: title, decoration: const InputDecoration(labelText: 'عنوان الجلسة')),
                  const SizedBox(height: 8),
                  TextField(controller: meeting, textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: 'رابط Google Meet', hintText: 'https://meet.google.com/xxx-yyyy-zzz')),
                  const SizedBox(height: 8),
                  TextField(controller: start, textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'بداية الجلسة (ISO 8601 مع المنطقة الزمنية)', hintText: '2026-12-20T17:00:00+03:00')),
                  const SizedBox(height: 8),
                  TextField(controller: end, textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'نهاية الجلسة (ISO 8601 مع المنطقة الزمنية)', hintText: '2026-12-20T18:00:00+03:00')),
                  if (errorText != null) ...[
                    const SizedBox(height: 8),
                    Text(errorText!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 4),
                  Text('أدخل التوقيت مع إزاحة المنطقة الزمنية لضمان عرضه بشكل صحيح للطلاب.',
                    style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final sessionId = id.text.trim();
                  final safeSessionId = RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(sessionId);
                  final existingIds = (_raw?['liveSessions'] as List? ?? const [])
                      .whereType<Map>().map((item) => item['id']?.toString())
                      .whereType<String>().toSet();
                  final meetingUri = Uri.tryParse(meeting.text.trim());
                  final startText = start.text.trim();
                  final endText = end.text.trim();
                  final timezonePattern = RegExp(r'(?:Z|[+-]\d{2}:\d{2})$');
                  final startAt = DateTime.tryParse(startText);
                  final endAt = DateTime.tryParse(endText);
                  if (!safeSessionId || existingIds.contains(sessionId)) {
                    setDialogState(() => errorText = 'رمز الجلسة يجب أن يكون صالحاً وفريداً.');
                    return;
                  }
                  if (title.text.trim().isEmpty) {
                    setDialogState(() => errorText = 'عنوان الجلسة مطلوب.');
                    return;
                  }
                  if (meetingUri == null || meetingUri.scheme != 'https' ||
                      meetingUri.host.toLowerCase() != 'meet.google.com' ||
                      meetingUri.userInfo.isNotEmpty) {
                    setDialogState(() => errorText = 'استخدم رابطاً صالحاً وآمناً من meet.google.com.');
                    return;
                  }
                  if (!timezonePattern.hasMatch(startText) || !timezonePattern.hasMatch(endText) ||
                      startAt == null || endAt == null || !endAt.isAfter(startAt)) {
                    setDialogState(() => errorText = 'أدخل تاريخين صالحين مع المنطقة الزمنية، ويجب أن تكون النهاية بعد البداية.');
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
      FocusManager.instance.primaryFocus?.unfocus();
      await WidgetsBinding.instance.endOfFrame;
      id.dispose(); title.dispose(); meeting.dispose(); start.dispose(); end.dispose();
      return;
    }
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول مجدداً.');
      final versionValue = _raw?['version'];
      final version = versionValue is num ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '') ?? 0;
      if (version < 1) throw const FormatException('إصدار المستوى غير صالح؛ أعد تحميل المستوى.');
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'session': {
            'id': id.text.trim(), 'provider': 'google_meet',
            'title': {'ar': title.text.trim(), 'en': title.text.trim()},
            'startsAt': DateTime.parse(start.text.trim()).toUtc().toIso8601String(),
            'endsAt': DateTime.parse(end.text.trim()).toUtc().toIso8601String(),
            'meetingUrl': meeting.text.trim(),
          },
          'expectedVersion': version,
        })).timeout(const Duration(seconds: 20));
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
      setState(() { _message = 'تمت جدولة الجلسة ونشرها للطلاب المسجلين.'; _error = false; });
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

  List<String> get _activeEditorLocales {
    final configured = widget.locales
        .map((locale) => locale.trim())
        .where((locale) => locale.isNotEmpty)
        .toSet()
        .toList();
    return configured.isEmpty ? const ['ar'] : configured;
  }

  Future<Map<String, dynamic>?> _editQuestionDialog({Map<String, dynamic>? existing}) async {
    final id = TextEditingController(
      text: existing?['id']?.toString() ??
          ('question-' + DateTime.now().microsecondsSinceEpoch.toString()),
    );
    final localeCodes = _activeEditorLocales;
    final primaryLocale = localeCodes.first;
    final promptValue = existing?['prompt'];
    final existingPromptValues = promptValue is Map
        ? Map<String, dynamic>.from(promptValue)
        : <String, dynamic>{
            if (promptValue != null && promptValue.toString().trim().isNotEmpty)
              primaryLocale: promptValue.toString(),
          };
    final promptControllers = <String, TextEditingController>{
      for (final locale in localeCodes)
        locale: TextEditingController(
          text: existingPromptValues[locale]?.toString() ?? '',
        ),
    };
    final points = TextEditingController(
      text: existing?['points']?.toString() ?? '1',
    );
    final typeValue = existing?['type']?.toString() ?? 'single_choice';
    String type = const {
      'single_choice',
      'multiple_choice',
      'short_answer',
      'true_false',
    }.contains(typeValue)
        ? typeValue
        : 'single_choice';
    var required = existing?['required'] != false;

    final options = (existing?['options'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    if (options.isEmpty && type != 'short_answer') {
      options.addAll([
        {'id': 'option_a', 'text': {primaryLocale: 'الخيار الأول'}},
        {'id': 'option_b', 'text': {primaryLocale: 'الخيار الثاني'}},
      ]);
    }

    String optionTextForLocale(Map<String, dynamic> option, String locale) {
      final raw = option['text'] ?? option['label'];
      if (raw is Map) return raw[locale]?.toString() ?? '';
      return locale == primaryLocale ? raw?.toString() ?? '' : '';
    }

    final optionLineControllers = <String, TextEditingController>{
      for (final locale in localeCodes)
        locale: TextEditingController(
          text: options.any(
                  (option) => optionTextForLocale(option, locale).trim().isNotEmpty,
                )
              ? options
                  .map((option) =>
                      (option['id']?.toString() ?? '') + '|' +
                      optionTextForLocale(option, locale))
                  .join('\n')
              : '',
        ),
    };
    final optionIds = TextEditingController(
      text: (existing?['correctOptionIds'] as List? ??
              (existing?['correctOptionId'] == null
                  ? const []
                  : [existing?['correctOptionId']]))
          .map((value) => value.toString())
          .join(', '),
    );
    final correctTexts = TextEditingController(
      text: (existing?['correctTextAnswers'] as List? ?? const [])
          .map((value) => value.toString())
          .join('\n'),
    );

    String trueFalseLines(String locale) => switch (locale) {
          'ar' => 'true|صح\nfalse|خطأ',
          'tr' => 'true|Doğru\nfalse|Yanlış',
          'en' => 'true|True\nfalse|False',
          _ => 'true|True\nfalse|False',
        };

    String? error;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'إضافة سؤال' : 'تحرير السؤال'),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      key: const ValueKey('assessment-question-id'),
                      controller: id,
                      decoration: const InputDecoration(
                        labelText: 'رمز السؤال',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final locale in localeCodes) ...[
                      TextField(
                        key: ValueKey(
                          locale == primaryLocale
                              ? 'assessment-question-prompt'
                              : 'assessment-question-prompt-$locale',
                        ),
                        controller: promptControllers[locale],
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText: 'نص السؤال ($locale)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(
                        labelText: 'نوع السؤال',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'single_choice',
                          child: Text('اختيار من متعدد — إجابة واحدة'),
                        ),
                        DropdownMenuItem(
                          value: 'multiple_choice',
                          child: Text('اختيارات متعددة — أكثر من إجابة'),
                        ),
                        DropdownMenuItem(
                          value: 'true_false',
                          child: Text('صح أو خطأ'),
                        ),
                        DropdownMenuItem(
                          value: 'short_answer',
                          child: Text('إجابة نصية قصيرة'),
                        ),
                      ],
                      onChanged: (value) => setDialogState(() {
                        type = value ?? 'single_choice';
                        if (type == 'true_false') {
                          for (final locale in localeCodes) {
                            optionLineControllers[locale]!.text =
                                trueFalseLines(locale);
                          }
                          optionIds.text = 'true';
                        } else if (type != 'short_answer' &&
                            optionLineControllers[primaryLocale]!.text
                                .trim()
                                .isEmpty) {
                          optionLineControllers[primaryLocale]!.text =
                              'option_a|الخيار الأول\noption_b|الخيار الثاني';
                        }
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('assessment-question-points'),
                      controller: points,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'الدرجة',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    SwitchListTile(
                      key: const ValueKey('assessment-question-required'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('سؤال إلزامي'),
                      subtitle: const Text(
                        'يجب على الطالب الإجابة عن هذا السؤال قبل تسليم الاختبار.',
                      ),
                      value: required,
                      onChanged: (value) =>
                          setDialogState(() => required = value),
                    ),
                    if (type != 'short_answer') ...[
                      const SizedBox(height: 10),
                      for (final locale in localeCodes) ...[
                        TextField(
                          key: ValueKey(
                            locale == primaryLocale
                                ? 'assessment-question-options'
                                : 'assessment-question-options-$locale',
                          ),
                          controller: optionLineControllers[locale],
                          minLines: 3,
                          maxLines: 7,
                          decoration: InputDecoration(
                            labelText: 'خيارات السؤال ($locale)',
                            helperText:
                                'سطر لكل خيار: الرمز|النص. استخدم الرموز نفسها في جميع اللغات.',
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        key: const ValueKey(
                            'assessment-question-correct-options'),
                        controller: optionIds,
                        decoration: InputDecoration(
                          labelText: type == 'single_choice' ||
                                  type == 'true_false'
                              ? 'رمز الإجابة الصحيحة'
                              : 'رموز الإجابات الصحيحة مفصولة بفواصل',
                          helperText: 'استخدم رموز الخيارات المكتوبة أعلاه.',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('assessment-question-correct-text'),
                        controller: correctTexts,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'الإجابات النصية المقبولة',
                          helperText: 'اكتب كل صيغة مقبولة في سطر مستقل.',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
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
                  final questionId = id.text.trim();
                  final score = num.tryParse(points.text.trim());
                  final safeQuestionId =
                      RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$')
                          .hasMatch(questionId);
                  final localizedPrompt =
                      Map<String, dynamic>.from(existingPromptValues);
                  for (final locale in localeCodes) {
                    final value = promptControllers[locale]!.text.trim();
                    if (value.isEmpty) {
                      localizedPrompt.remove(locale);
                    } else {
                      localizedPrompt[locale] = value;
                    }
                  }
                  final promptMissing = localizedPrompt.values.every(
                    (value) => value.toString().trim().isEmpty,
                  );
                  if (!safeQuestionId ||
                      promptMissing ||
                      score == null ||
                      score <= 0) {
                    setDialogState(() => error =
                        'رمز السؤال يجب أن يكون صالحاً، وأدخل نصاً في لغة واحدة على الأقل ودرجة أكبر من صفر.');
                    return;
                  }

                  final question = <String, dynamic>{
                    ...?existing,
                    'id': questionId,
                    'prompt': localizedPrompt,
                    'type': type,
                    'points': score,
                    'required': required,
                  };

                  if (type == 'short_answer') {
                    final accepted = correctTexts.text
                        .split('\n')
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toList();
                    if (accepted.isEmpty) {
                      setDialogState(() => error =
                          'أدخل إجابة نصية صحيحة واحدة على الأقل.');
                      return;
                    }
                    question.remove('options');
                    question.remove('correctOptionId');
                    question.remove('correctOptionIds');
                    question['correctTextAnswers'] = accepted;
                  } else {
                    Map<String, String>? parseOptionLines(String locale) {
                      final parsed = <String, String>{};
                      for (final line
                          in optionLineControllers[locale]!.text.split('\n')) {
                        if (line.trim().isEmpty) continue;
                        final separator = line.indexOf('|');
                        if (separator <= 0 || separator == line.length - 1) {
                          error =
                              'صيغة أحد الخيارات غير صحيحة في اللغة $locale. استخدم الرمز|نص الخيار.';
                          return null;
                        }
                        final optionId = line.substring(0, separator).trim();
                        final optionText =
                            line.substring(separator + 1).trim();
                        if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$')
                                .hasMatch(optionId) ||
                            optionText.isEmpty ||
                            parsed.containsKey(optionId)) {
                          error =
                              'رموز الخيارات في اللغة $locale يجب أن تكون صالحة وفريدة، والنص غير فارغ.';
                          return null;
                        }
                        parsed[optionId] = optionText;
                      }
                      return parsed;
                    }

                    final primaryOptions = parseOptionLines(primaryLocale);
                    if (primaryOptions == null) {
                      setDialogState(() {});
                      return;
                    }
                    if (primaryOptions.length < 2) {
                      setDialogState(() => error =
                          'أدخل خيارين على الأقل في اللغة الأساسية ($primaryLocale).');
                      return;
                    }

                    final localizedOptionTexts =
                        <String, Map<String, String>>{
                      for (final optionId in primaryOptions.keys)
                        optionId: {primaryLocale: primaryOptions[optionId]!},
                    };
                    for (final locale in localeCodes.skip(1)) {
                      final raw = optionLineControllers[locale]!.text.trim();
                      if (raw.isEmpty) continue;
                      final translated = parseOptionLines(locale);
                      if (translated == null) {
                        setDialogState(() {});
                        return;
                      }
                      if (translated.length != primaryOptions.length ||
                          translated.keys.any(
                            (optionId) => !primaryOptions.containsKey(optionId),
                          )) {
                        setDialogState(() => error =
                            'يجب استخدام رموز الخيارات نفسها في جميع اللغات.');
                        return;
                      }
                      for (final entry in translated.entries) {
                        localizedOptionTexts[entry.key]![locale] = entry.value;
                      }
                    }

                    final correct = optionIds.text
                        .split(',')
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toSet();
                    if (correct.isEmpty ||
                        correct.any(
                            (optionId) => !primaryOptions.containsKey(optionId))) {
                      setDialogState(() => error =
                          'حدد إجابة صحيحة واحدة على الأقل من الخيارات المدخلة.');
                      return;
                    }
                    if (type == 'single_choice' && correct.length != 1) {
                      setDialogState(() => error =
                          'سؤال الاختيار الواحد يحتاج إجابة صحيحة واحدة فقط.');
                      return;
                    }
                    if (type == 'true_false' &&
                        (primaryOptions.length != 2 ||
                            !primaryOptions.containsKey('true') ||
                            !primaryOptions.containsKey('false') ||
                            correct.length != 1)) {
                      setDialogState(() => error =
                          'سؤال صح أو خطأ يجب أن يحتوي الخيارين true وfalse وإجابة صحيحة واحدة فقط.');
                      return;
                    }

                    final previousOptionsById = {
                      for (final option in options)
                        if (option['id'] != null)
                          option['id'].toString(): option,
                    };
                    final parsed = <Map<String, dynamic>>[];
                    for (final optionId in primaryOptions.keys) {
                      final previous = previousOptionsById[optionId];
                      final option = previous == null
                          ? <String, dynamic>{'id': optionId}
                          : Map<String, dynamic>.from(previous);
                      final rawText = option['text'] ?? option['label'];
                      final textMap = rawText is Map
                          ? Map<String, dynamic>.from(rawText)
                          : <String, dynamic>{
                              if (rawText != null &&
                                  rawText.toString().trim().isNotEmpty)
                                primaryLocale: rawText.toString(),
                            };
                      for (final locale in localeCodes) {
                        final translated =
                            localizedOptionTexts[optionId]?[locale];
                        if (translated == null) {
                          textMap.remove(locale);
                        } else {
                          textMap[locale] = translated;
                        }
                      }
                      option.remove('label');
                      option['id'] = optionId;
                      option['text'] = textMap;
                      parsed.add(option);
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

    // Keep text controllers alive until the dialog route has completed its
    // closing frame; disposing them immediately after Navigator.pop can race
    // with TextField's focus/semantics teardown.
    FocusManager.instance.primaryFocus?.unfocus();
    await WidgetsBinding.instance.endOfFrame;
    id.dispose();
    for (final controller in promptControllers.values) {
      controller.dispose();
    }
    for (final controller in optionLineControllers.values) {
      controller.dispose();
    }
    points.dispose();
    optionIds.dispose();
    correctTexts.dispose();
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
                      key: const ValueKey('assessment-id-field'),
                      controller: idController,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'رمز الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('assessment-title-field'),
                      controller: titleController,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الاختبار',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('assessment-threshold-field'),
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
                      TextButton.icon(
                        key: const ValueKey('assessment-add-question'),
                        onPressed: () async {
                          final question = await _editQuestionDialog();
                          if (question != null) setDialogState(() => draftQuestions.add(question));
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة سؤال'),
                      ),
                    ]),
                    if (draftQuestions.isEmpty)
                      const Padding(padding: EdgeInsets.all(12), child: Text('لم تتم إضافة أسئلة بعد. أضف سؤالاً واحداً على الأقل.')),
                    ...draftQuestions.asMap().entries.map((entry) {
                      final index = entry.key;
                      final question = entry.value;
                      final promptValue = question['prompt'];
                      dynamic promptText = promptValue;
                      if (promptValue is Map) {
                        promptText = '';
                        for (final locale in _activeEditorLocales) {
                          final candidate = promptValue[locale];
                          if (candidate != null && candidate.toString().trim().isNotEmpty) {
                            promptText = candidate;
                            break;
                          }
                        }
                        if (promptText.toString().isEmpty) {
                          for (final candidate in promptValue.values) {
                            if (candidate != null && candidate.toString().trim().isNotEmpty) {
                              promptText = candidate;
                              break;
                            }
                          }
                        }
                      }
                      final typeLabel = switch (question['type']?.toString()) {
                        'multiple_choice' => 'اختيارات متعددة',
                        'true_false' => 'صح أو خطأ',
                        'short_answer' => 'إجابة نصية',
                        _ => 'اختيار واحد',
                      };
                      return Card(child: ListTile(
                        leading: CircleAvatar(child: Text((index + 1).toString())),
                        title: Text(promptText?.toString() ?? question['id'].toString()),
                        subtitle: Text(
                          typeLabel + ' • ' +
                          (question['points'] ?? 1).toString() + ' درجة • ' +
                          (question['required'] == false ? 'اختياري' : 'إلزامي') +
                          ' • ' + question['id'].toString(),
                        ),
                        trailing: Wrap(children: [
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
    // Let the dialog's closing frame detach TextFields and focus listeners
    // before disposing the controllers they reference.
    FocusManager.instance.primaryFocus?.unfocus();
    await WidgetsBinding.instance.endOfFrame;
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
          : ((existing['version'] is num)
              ? (existing['version'] as num).toInt()
              : int.tryParse(existing['version']?.toString() ?? '') ?? 1);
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
    final unit = _UnitDraft(
      id: _newDocumentId('unit', existingIds),
      title: 'وحدة جديدة',
      localizedTitleCtrls: _localizedTitleControllers(null),
    );
    _watchUnit(unit);
    setState(() => _units.add(unit));
    _scheduleAutosave();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر مرئي — ${widget.levelId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: _autosaveDirty ? 'احفظ التغييرات قبل إعادة التحميل' : 'إعادة تحميل المستوى',
              onPressed: _loading || _saving || _uploadingMedia || _autosaveDirty ? null : _load,
            ),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              onPressed: _loading || _saving || _uploadingMedia ? null : _save,
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _loading || _uploadingMedia || _saving ? null : _addUnit,
          icon: const Icon(Icons.add),
          label: const Text('وحدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    key: const ValueKey('level-title-primary'),
                    controller: _levelTitle,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  for (final entry in _levelLocalizedTitleControllers.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        key: ValueKey('level-title-locale-${entry.key}'),
                        controller: entry.value,
                        decoration: InputDecoration(
                          labelText: 'عنوان المستوى (${entry.key})',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  if (_raw != null && _canReviewDocument(_raw!, level: true)) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _reviewContent('level', widget.levelId, 'approve'),
                          icon: const Icon(Icons.verified_outlined),
                          label: const Text('اعتماد المستوى'),
                        ),
                        TextButton.icon(
                          onPressed: () => _reviewContent('level', widget.levelId, 'reject'),
                          icon: const Icon(Icons.assignment_return_outlined),
                          label: const Text('رفض المستوى'),
                        ),
                      ],
                    ),
                  ],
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
                                    key: ValueKey('unit-title-primary-${_units[i].id}'),
                                    controller: _units[i].titleCtrl,
                                    decoration: const InputDecoration(labelText: 'عنوان الوحدة'),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: _saving || _uploadingMedia ? null : () {
                                    setState(() {
                                      _units[i].dispose();
                                      _units.removeAt(i);
                                    });
                                    _scheduleAutosave();
                                  },
                                ),
                              ],
                            ),
                            for (final entry in _units[i].localizedTitleCtrls.entries)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: TextField(
                                  key: ValueKey('unit-title-locale-${_units[i].id}-${entry.key}'),
                                  controller: entry.value,
                                  decoration: InputDecoration(
                                    labelText: 'عنوان الوحدة (${entry.key})',
                                  ),
                                ),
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
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final entry in _units[i].lessons[j].localizedTitleCtrls.entries)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 8),
                                        child: TextField(
                                          key: ValueKey('lesson-title-locale-${_units[i].lessons[j].id}-${entry.key}'),
                                          controller: entry.value,
                                          decoration: InputDecoration(
                                            labelText: 'عنوان الدرس (${entry.key})',
                                          ),
                                        ),
                                      ),
                                    TextField(
                                      controller: _units[i].lessons[j].mediaCtrl,
                                      decoration: const InputDecoration(labelText: 'mediaId (اختياري)'),
                                    ),
                                    ExpansionTile(
                                      key: ValueKey('lesson-content-${_units[i].lessons[j].id}'),
                                      tilePadding: EdgeInsets.zero,
                                      title: Text('محتوى الدرس (${_lessonBlockCount(_units[i].lessons[j])} كتلة)'),
                                      subtitle: const Text('نصوص، صور، تسجيلات، حوار، Excel، كود وأنشطة'),
                                      children: [
                                        LessonBlocksEditor(
                                          value: _units[i].lessons[j].blocksCtrl.text,
                                          locales: widget.locales,
                                          onChanged: (value) => setState(() {
                                            _units[i].lessons[j].blocksCtrl.text = value;
                                          }),
                                        ),
                                        Align(
                                          alignment: AlignmentDirectional.centerStart,
                                          child: PopupMenuButton<String>(
                                            tooltip: 'إضافة كتلة محتوى',
                                            onSelected: (type) => _appendLessonBlock(_units[i].lessons[j], type),
                                            itemBuilder: (context) => const [
                                              PopupMenuItem(value: 'text', child: Text('نص متعدد اللغات')),
                                              PopupMenuItem(value: 'rich_text', child: Text('نص منسق')),
                                              PopupMenuItem(value: 'heading', child: Text('عنوان')),
                                              PopupMenuItem(value: 'quote', child: Text('اقتباس')),
                                              PopupMenuItem(value: 'image', child: Text('صورة')),
                                              PopupMenuItem(value: 'diagram', child: Text('مخطط أو رسم توضيحي')),
                                              PopupMenuItem(value: 'flashcards', child: Text('بطاقات تعليمية')),
                                              PopupMenuItem(value: 'audio', child: Text('تسجيل صوتي')),
                                              PopupMenuItem(value: 'audio_text', child: Text('صوت مع نص وتوقيت')),
                                              PopupMenuItem(value: 'video', child: Text('فيديو')),
                                              PopupMenuItem(value: 'pdf', child: Text('ملف PDF')),
                                              PopupMenuItem(value: 'file', child: Text('ملف مرفق')),
                                              PopupMenuItem(value: 'dialogue', child: Text('حوار')),
                                              PopupMenuItem(value: 'vocabulary_card', child: Text('بطاقة مفردة/مفهوم')),
                                              PopupMenuItem(value: 'spreadsheet_exercise', child: Text('تمرين Excel / جدول بيانات')),
                                              PopupMenuItem(value: 'code', child: Text('كود برمجي')),
                                              PopupMenuItem(value: 'code_exercise', child: Text('تمرين برمجي')),
                                              PopupMenuItem(value: 'formula', child: Text('معادلة')),
                                              PopupMenuItem(value: 'table', child: Text('جدول')),
                                              PopupMenuItem(value: 'interactive_activity', child: Text('نشاط تفاعلي')),
                                              PopupMenuItem(value: 'quiz_ref', child: Text('ربط اختبار')),
                                              PopupMenuItem(value: 'callout', child: Text('ملاحظة/تنبيه')),
                                            ],
                                            child: const Padding(
                                              padding: EdgeInsets.symmetric(vertical: 8),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(Icons.add_circle_outline),
                                                  SizedBox(width: 8),
                                                  Text('إضافة كتلة محتوى'),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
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
                                    if (_canReviewDocument(_units[i].lessons[j].original))
                                      PopupMenuButton<String>(
                                        tooltip: 'مراجعة الدرس',
                                        onSelected: (decision) => _reviewContent(
                                          'lesson',
                                          _units[i].lessons[j].id,
                                          decision,
                                        ),
                                        itemBuilder: (context) => const [
                                          PopupMenuItem(value: 'approve', child: Text('اعتماد الدرس')),
                                          PopupMenuItem(value: 'reject', child: Text('رفض الدرس')),
                                        ],
                                        icon: const Icon(Icons.fact_check_outlined),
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
                              onPressed: _saving || _uploadingMedia ? null : () {
                                final existingIds = _units
                                    .expand((unit) => unit.lessons)
                                    .map((lesson) => lesson.idCtrl.text.trim());
                                final lesson = _LessonDraft(
                                  id: _newDocumentId('lesson', existingIds),
                                  title: 'درس جديد',
                                  localizedTitleCtrls: _localizedTitleControllers(null),
                                );
                                _watchLesson(lesson);
                                setState(() => _units[i].lessons.add(lesson));
                                _scheduleAutosave();
                              },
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
                        trailing: Wrap(children: [
                            if (_canReviewDocument(assessment))
                              PopupMenuButton<String>(
                                tooltip: 'مراجعة الاختبار',
                                onSelected: (decision) => _reviewContent(
                                  'assessment',
                                  assessment['id'].toString(),
                                  decision,
                                ),
                                itemBuilder: (context) => const [
                                  PopupMenuItem(value: 'approve', child: Text('اعتماد الاختبار')),
                                  PopupMenuItem(value: 'reject', child: Text('رفض الاختبار')),
                                ],
                                icon: const Icon(Icons.fact_check_outlined),
                              ),
                            IconButton(
                              tooltip: 'تحرير الاختبار والأسئلة',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: _saving || _uploadingMedia
                                  ? null
                                  : () => _editAssessment(existing: assessment),
                            ),
                          ],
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
                      if (widget.canManageLiveSessions)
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
  _UnitDraft({
    required this.id,
    required String title,
    Map<String, dynamic> original = const {},
    Map<String, TextEditingController> localizedTitleCtrls = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        localizedTitleCtrls = Map<String, TextEditingController>.from(localizedTitleCtrls),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final Map<String, TextEditingController> localizedTitleCtrls;
  final Map<String, dynamic> original;
  final List<_LessonDraft> lessons = [];

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    for (final controller in localizedTitleCtrls.values) {
      controller.dispose();
    }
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
    List<Map<String, dynamic>> blocks = const [],
    Map<String, dynamic> original = const {},
    Map<String, TextEditingController> localizedTitleCtrls = const {},
  })  : idCtrl = TextEditingController(text: id),
        titleCtrl = TextEditingController(text: title),
        mediaCtrl = TextEditingController(text: mediaId),
        blocksCtrl = TextEditingController(text: const JsonEncoder.withIndent('  ').convert(blocks)),
        localizedTitleCtrls = Map<String, TextEditingController>.from(localizedTitleCtrls),
        media = Map<String, dynamic>.from(media),
        original = Map<String, dynamic>.from(original);

  final String id;
  final TextEditingController idCtrl;
  final TextEditingController titleCtrl;
  final TextEditingController mediaCtrl;
  final TextEditingController blocksCtrl;
  final Map<String, TextEditingController> localizedTitleCtrls;
  final Map<String, dynamic> media;
  final Map<String, dynamic> original;

  void dispose() {
    idCtrl.dispose();
    titleCtrl.dispose();
    mediaCtrl.dispose();
    blocksCtrl.dispose();
    for (final controller in localizedTitleCtrls.values) {
      controller.dispose();
    }
  }
}
