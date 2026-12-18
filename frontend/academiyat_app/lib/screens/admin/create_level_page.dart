import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CreateLevelAction = Future<void> Function(String levelId, String title);

class CreateLevelPage extends StatefulWidget {
  const CreateLevelPage({
    required this.academyId,
    required this.courseId,
    this.createLevel,
    super.key,
  });

  final String academyId;
  final String courseId;
  final CreateLevelAction? createLevel;

  @override
  State<CreateLevelPage> createState() => _CreateLevelPageState();
}

class _CreateLevelPageState extends State<CreateLevelPage> {
  final _auth = AuthService();
  final _levelId = TextEditingController();
  final _titleAr = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _levelId.dispose();
    _titleAr.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy || !mounted) return;
    final levelId = _levelId.text.trim();
    final title = _titleAr.text.trim();
    if (levelId.isEmpty || title.isEmpty) {
      setState(() {
        _message = 'أدخل رمز المستوى وعنوانه.';
        _error = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final injectedAction = widget.createLevel;
      if (injectedAction != null) {
        await injectedAction(levelId, title);
        if (!mounted) return;
        Navigator.of(context).pop(true);
        return;
      }

      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول.');
      if (!mounted) return;

      final courseUri = Uri.parse(
        '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}',
      );
      final courseResponse = await http.get(
        courseUri,
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (courseResponse.statusCode != 200) {
        throw Exception('تعذر قراءة بيانات الدورة لتحديد إصدارها (HTTP ${courseResponse.statusCode}).');
      }
      final course = jsonDecode(utf8.decode(courseResponse.bodyBytes));
      if (course is! Map) throw const FormatException('بيانات الدورة غير صحيحة.');
      final versionValue = course['contentVersion'];
      final expectedCourseVersion = versionValue is num
          ? versionValue.toInt()
          : int.tryParse(versionValue?.toString() ?? '');
      if (expectedCourseVersion == null || expectedCourseVersion < 1) {
        throw const FormatException('إصدار محتوى الدورة غير صالح.');
      }

      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}/levels',
      );
      final response = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'level': {
            'documentType': 'level',
            'id': levelId,
            'courseId': widget.courseId,
            'title': {'ar': title, 'en': title},
            'units': <Map<String, dynamic>>[],
            'assessments': <Map<String, dynamic>>[],
          },
          'expectedCourseVersion': expectedCourseVersion,
        }),
      ).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 201 && response.statusCode != 200) {
        final decoded = response.body.isEmpty
            ? null
            : jsonDecode(utf8.decode(response.bodyBytes));
        final code = decoded is Map
            ? (decoded['code'] ?? decoded['title'] ?? decoded['detail'])
            : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء المستوى (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('مستوى جديد — ${widget.courseId}')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('${widget.academyId} / ${widget.courseId}'),
            const SizedBox(height: 16),
            TextField(
              controller: _levelId,
              decoration: const InputDecoration(
                labelText: 'رمز المستوى',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleAr,
              decoration: const InputDecoration(
                labelText: 'عنوان المستوى',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (_message != null)
              Text(
                _message!,
                style: TextStyle(
                  color: _error
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _create,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('إنشاء المستوى'),
            ),
          ],
        ),
      ),
    );
  }
}
