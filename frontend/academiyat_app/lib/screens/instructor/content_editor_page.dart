import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

typedef ContentLevelLoader = Future<Map<String, dynamic>> Function();
typedef ContentLevelSaver = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> document,
  int expectedVersion,
);

class ContentEditorPage extends StatefulWidget {
  const ContentEditorPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.loadLevel,
    this.saveLevel,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final ContentLevelLoader? loadLevel;
  final ContentLevelSaver? saveLevel;

  @override
  State<ContentEditorPage> createState() => _ContentEditorPageState();
}

class _ContentEditorPageState extends State<ContentEditorPage> {
  final _auth = AuthService();
  final _titleAr = TextEditingController();
  final _rawJson = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _message;
  bool _messageIsError = false;
  Map<String, dynamic>? _level;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleAr.dispose();
    _rawJson.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final t = await _auth.ensureAccessToken();
    if (t == null || t.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return t;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      late final Map<String, dynamic> level;
      if (widget.loadLevel != null) {
        // Injectable read seam keeps production API behavior intact while
        // allowing deterministic widget coverage without a live backend.
        level = await widget.loadLevel!();
      } else {
        final token = await _token();
        if (!mounted) return;
        final paths = [
          '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}',
          '$apiBaseUrl/api/v1/educator/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}',
        ];
        http.Response? response;
        for (final path in paths) {
          final r = await http.get(
            Uri.parse(path),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 15));
          if (r.statusCode == 200) {
            response = r;
            break;
          }
          if (r.statusCode == 401) {
            await _auth.clearToken();
            throw Exception('انتهت الجلسة.');
          }
        }
        if (response == null) {
          throw Exception('تعذر تحميل المستوى للتحرير (تحقق من الصلاحيات).');
        }
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! Map) {
          throw const FormatException('صيغة المستوى غير صحيحة');
        }
        level = Map<String, dynamic>.from(decoded);
      }
      if (!mounted) return;
      final title = level['title'];
      _titleAr.text = title is Map ? (title['ar'] ?? '').toString() : (title ?? '').toString();
      _rawJson.text = const JsonEncoder.withIndent('  ').convert(level);
      setState(() {
        _level = level;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      Map<String, dynamic> payload;
      try {
        final decoded = jsonDecode(_rawJson.text);
        if (decoded is! Map) {
          throw const FormatException('يجب أن يكون محتوى المستوى كائن JSON.');
        }
        payload = Map<String, dynamic>.from(decoded);
      } on FormatException catch (error) {
        throw Exception('صيغة JSON غير صحيحة: ${error.message}');
      }
      if (_titleAr.text.trim().isNotEmpty) {
        payload['title'] = {
          'ar': _titleAr.text.trim(),
          'en': (payload['title'] is Map ? payload['title']['en'] : null) ??
              _titleAr.text.trim(),
        };
      }

      final levelVersion = _level?['version'];
      final expectedVersion = levelVersion is num
          ? levelVersion.toInt()
          : int.tryParse(levelVersion?.toString() ?? '') ?? 1;
      late final Map<String, dynamic> savedDocument;
      if (widget.saveLevel != null) {
        savedDocument = await widget.saveLevel!(payload, expectedVersion);
      } else {
        final token = await _token();
        if (!mounted) return;
        final path =
            '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels/${Uri.encodeComponent(widget.levelId)}';
        final response = await http.put(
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
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة.');
        }
        if (response.statusCode != 200 && response.statusCode != 204) {
          final decodedError = response.body.isEmpty
              ? null
              : jsonDecode(utf8.decode(response.bodyBytes));
          final code = decodedError is Map
              ? (decodedError['code'] ?? decodedError['title'] ?? decodedError['detail'])
              : null;
          throw Exception(
            code?.toString() ?? 'تعذر حفظ المستوى (HTTP ${response.statusCode}).',
          );
        }
        final savedValue = response.body.isEmpty
            ? payload
            : jsonDecode(utf8.decode(response.bodyBytes));
        savedDocument = savedValue is Map
            ? Map<String, dynamic>.from(savedValue)
            : payload;
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم حفظ المستوى بنجاح.';
        _messageIsError = false;
        _level = savedDocument;
        _rawJson.text = const JsonEncoder.withIndent('  ').convert(savedDocument);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('محرر المستوى — ${widget.levelId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _loading || _saving ? null : _load,
            ),
            IconButton(
              icon: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              onPressed: _loading || _saving ? null : _save,
              tooltip: 'حفظ',
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('${widget.academyId} / ${widget.courseId} / ${widget.levelId}',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _titleAr,
                    decoration: const InputDecoration(
                      labelText: 'عنوان المستوى (عربي)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('محتوى JSON للمستوى', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _rawJson,
                    maxLines: 18,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: '{ "title": {...}, "units": [...] }',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_message != null)
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _messageIsError
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save),
                    label: const Text('حفظ التعديلات'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                      );
                    },
                    child: const Text('الحساب / تسجيل الدخول'),
                  ),
                ],
              ),
      ),
    );
  }
}
