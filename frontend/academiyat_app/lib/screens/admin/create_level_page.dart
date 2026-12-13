import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class CreateLevelPage extends StatefulWidget {
  const CreateLevelPage({
    required this.academyId,
    required this.courseId,
    super.key,
  });

  final String academyId;
  final String courseId;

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
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null) throw Exception('سجّل الدخول.');
      final paths = [
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels',
        '$apiBaseUrl/api/v1/educator/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/levels',
      ];
      http.Response? res;
      for (final p in paths) {
        final r = await http.post(
          Uri.parse(p),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'id': _levelId.text.trim(),
            'title': {'ar': _titleAr.text.trim(), 'en': _titleAr.text.trim()},
            'units': <Map<String, dynamic>>[],
          }),
        ).timeout(const Duration(seconds: 20));
        if (r.statusCode == 200 || r.statusCode == 201) {
          res = r;
          break;
        }
      }
      if (res == null) throw Exception('تعذر إنشاء المستوى (تحقق من الصلاحيات).');
      setState(() {
        _message = 'تم إنشاء المستوى ${_levelId.text.trim()}';
        _error = false;
      });
    } catch (e) {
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
