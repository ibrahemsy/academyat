import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef CourseInstructorLoader = Future<List<Map<String, dynamic>>> Function();
typedef CourseInstructorAction = Future<void> Function(String email);

class CourseInstructorsPage extends StatefulWidget {
  const CourseInstructorsPage({
    required this.academyId,
    required this.courseId,
    required this.courseTitle,
    this.loadInstructors,
    this.assignInstructor,
    this.removeInstructor,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String courseTitle;
  /// Optional data operations for deterministic preview and widget testing.
  final CourseInstructorLoader? loadInstructors;
  final CourseInstructorAction? assignInstructor;
  final CourseInstructorAction? removeInstructor;

  @override
  State<CourseInstructorsPage> createState() => _CourseInstructorsPageState();
}

class _CourseInstructorsPageState extends State<CourseInstructorsPage> {
  final _auth = AuthService();
  final _email = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _instructors = [];

  String get _base =>
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/instructors';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  String _message(http.Response response) {
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map) {
        switch (data['code']?.toString()) {
          case 'active_instructor_membership_required':
            return 'يجب أن يكون البريد مرتبطاً بالأكاديمية بعضوية مدرس نشطة أولاً.';
          case 'instructor_email_invalid':
            return 'عنوان البريد الإلكتروني غير صالح.';
          case 'course_not_found':
            return 'الدورة غير موجودة.';
          case 'course_instructor_assignment_not_found':
            return 'هذا المدرّس غير مسند إلى الدورة.';
          case 'database_unavailable':
            return 'قاعدة البيانات غير متاحة حالياً.';
        }
        return (data['message'] ?? data['title'] ?? data['detail'] ?? data['code'])?.toString()
            ?? 'تعذر تنفيذ العملية.';
      }
    } catch (_) {}
    return 'تعذر تنفيذ العملية (HTTP ${response.statusCode}).';
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final injectedLoader = widget.loadInstructors;
      if (injectedLoader != null) {
        final items = await injectedLoader();
        if (!mounted) return;
        setState(() {
          _instructors = items;
          _loading = false;
        });
        return;
      }
      final token = await _token();
      if (!mounted) return;
      final response = await http.get(
        Uri.parse(_base),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) throw Exception(_message(response));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('صيغة قائمة المدرّسين غير صحيحة.');
      final items = decoded.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList(growable: false);
      if (!mounted) return;
      setState(() {
        _instructors = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _assign() async {
    if (!mounted || _saving) return;
    final email = _email.text.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _error = 'أدخل بريداً إلكترونياً صحيحاً.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final injectedAssign = widget.assignInstructor;
      if (injectedAssign != null) {
        await injectedAssign(email);
        if (!mounted) return;
        _email.clear();
        await _load();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم إسناد المدرّس إلى الدورة.')),
        );
        return;
      }
      final token = await _token();
      if (!mounted) return;
      final response = await http.put(
        Uri.parse(_base),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({'email': email}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201 && response.statusCode != 204) {
        throw Exception(_message(response));
      }
      _email.clear();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إسناد المدرّس إلى الدورة.')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove(String email) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء إسناد المدرّس'),
        content: Text('هل تريد إزالة $email من هذه الدورة؟ لن تُحذف عضويته من الأكاديمية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إزالة')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final injectedRemove = widget.removeInstructor;
      if (injectedRemove != null) {
        await injectedRemove(email);
        await _load();
        if (mounted) {
          setState(() {
            _instructors = _instructors
                .where((item) => item['email']?.toString() != email)
                .toList(growable: false);
          });
        }
        return;
      }
      final token = await _token();
      if (!mounted) return;
      final response = await http.delete(
        Uri.parse('$_base/${Uri.encodeComponent(email)}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 204) {
        throw Exception(_message(response));
      }
      await _load();
      if (mounted) {
        setState(() {
          _instructors = _instructors
              .where((item) => item['email']?.toString() != email)
              .toList(growable: false);
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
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
          title: const Text('مدرّسو الدورة'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              onPressed: _loading || _saving ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.courseTitle, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text('${widget.academyId} / ${widget.courseId}'),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني للمدرّس',
                        hintText: 'teacher@example.com',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      onSubmitted: (_) => _saving ? null : _assign(),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _assign,
                        icon: const Icon(Icons.person_add_alt_1),
                        label: const Text('إسناد المدرّس'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'يجب أن يمتلك المدرّس عضوية نشطة بدور «مدرّس» في الأكاديمية قبل إسناده إلى الدورة.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Material(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text('المدرّسون المسندون', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_loading)
              const Center(child: Padding(
                padding: EdgeInsets.all(28),
                child: CircularProgressIndicator(),
              ))
            else if (_instructors.isEmpty)
              const Card(child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('لم يتم إسناد مدرّسين إلى هذه الدورة بعد.', textAlign: TextAlign.center),
              ))
            else
              for (final instructor in _instructors)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                    title: Text(instructor['email']?.toString() ?? '—'),
                    subtitle: Text(instructor['assignedAt']?.toString() ?? ''),
                    trailing: IconButton(
                      tooltip: 'إلغاء الإسناد',
                      onPressed: _saving ? null : () => _remove(instructor['email']?.toString() ?? ''),
                      icon: const Icon(Icons.person_remove_outlined),
                    ),
                  ),
                ),
            if (_saving) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
