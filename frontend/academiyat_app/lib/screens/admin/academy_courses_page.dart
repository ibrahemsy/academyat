import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../catalogue/course_levels_page.dart';
import 'course_instructors_page.dart';

typedef AcademyCoursesLoader = Future<List<Map<String, dynamic>>> Function();

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, this.loadCourses, super.key});
  final String academyId;
  final AcademyCoursesLoader? loadCourses;
  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _courses;
  bool _busy = false;
  String? _message;

  @override
  void initState() { super.initState(); _courses = _load(); }

  Future<List<Map<String, dynamic>>> _load() async {
    final injectedLoader = widget.loadCourses;
    if (injectedLoader != null) return injectedLoader();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final uri = Uri.parse('$apiBaseUrl/api/v1/academies/' + Uri.encodeComponent(widget.academyId) + '/admin/catalog/courses');
    final response = await http.get(uri, headers: {'Authorization': 'Bearer $token'}).timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.'); }
    if (response.statusCode == 403) throw Exception('لا تملك صلاحية إدارة برامج هذه الأكاديمية.');
    if (response.statusCode != 200) throw Exception('تعذر تحميل البرامج (HTTP ' + response.statusCode.toString() + ').');
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['courses'] is! List) throw const FormatException('صيغة فهرس البرامج غير صحيحة.');
    return (decoded['courses'] as List).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _createCourse() async {
    final id = TextEditingController();
    final title = TextEditingController();
    final titleEn = TextEditingController();
    final description = TextEditingController();
    final amount = TextEditingController(text: '1000');
    final currency = TextEditingController(text: 'USD');
    bool isFree = true;
    String stage = 'professional';
    String? error;
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
          title: const Text('إنشاء برنامج / دورة'),
          content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: id, decoration: const InputDecoration(labelText: 'رمز الدورة (إنجليزي وأرقام)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم البرنامج أو الدورة بالعربية', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: titleEn, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'Course title (English)', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            TextField(controller: description, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'وصف الدورة', border: OutlineInputBorder())),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: stage,
              decoration: const InputDecoration(labelText: 'المجال / المرحلة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'basic', child: Text('أساسي')),
                DropdownMenuItem(value: 'secondary', child: Text('ثانوي')),
                DropdownMenuItem(value: 'university', child: Text('جامعي')),
                DropdownMenuItem(value: 'professional', child: Text('مهني')),
              ],
              onChanged: (v) => setDialogState(() => stage = v ?? 'professional'),
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('برنامج مجاني'), value: isFree, onChanged: (v) => setDialogState(() => isFree = v)),
            if (!isFree) ...[
              TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بأصغر وحدة نقدية', helperText: 'مثال: 1000 تعني 10.00', border: OutlineInputBorder())),
              const SizedBox(height: 8),
              TextField(controller: currency, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'رمز العملة', border: OutlineInputBorder())),
            ],
            if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ]))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () {
              final courseId = id.text.trim();
              final courseTitle = title.text.trim();
              if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(courseId) ||
                  courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                setDialogState(() => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.');
                return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': titleEn.text.trim()},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'إدارة مدرّسي الدورة',
                      icon: const Icon(Icons.people_alt_outlined),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => CourseInstructorsPage(
                          academyId: widget.academyId,
                          courseId: course['id'].toString(),
                          courseTitle: _titleOf(course),
                        ),
                      )),
                    ),
                    const Icon(Icons.chevron_left),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': courseTitle},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId)) {
                setDialogState(() => error = 'أدخل رمز دورة صحيحاً باستخدام الأحرف الإنجليزية والأرقام والشرطة فقط.');
                return;
              }
              if (courseTitle.isEmpty) {
                setDialogState(() => error = 'اسم الدورة بالعربية مطلوب.');
                return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': titleEn.text.trim()},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'إدارة مدرّسي الدورة',
                      icon: const Icon(Icons.people_alt_outlined),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => CourseInstructorsPage(
                          academyId: widget.academyId,
                          courseId: course['id'].toString(),
                          courseTitle: _titleOf(course),
                        ),
                      )),
                    ),
                    const Icon(Icons.chevron_left),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId) || courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                setDialogState(() => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.'); return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': courseTitle},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId) ||
                  courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                setDialogState(() => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.');
                return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': titleEn.text.trim()},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'إدارة مدرّسي الدورة',
                      icon: const Icon(Icons.people_alt_outlined),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => CourseInstructorsPage(
                          academyId: widget.academyId,
                          courseId: course['id'].toString(),
                          courseTitle: _titleOf(course),
                        ),
                      )),
                    ),
                    const Icon(Icons.chevron_left),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId) || courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                setDialogState(() => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.'); return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': courseTitle},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId)) {
                setDialogState(() => error = 'أدخل رمز دورة صحيحاً باستخدام الأحرف الإنجليزية والأرقام والشرطة فقط.');
                return;
              }
              if (courseTitle.isEmpty) {
                setDialogState(() => error = 'اسم الدورة بالعربية مطلوب.');
                return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': titleEn.text.trim()},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'إدارة مدرّسي الدورة',
                      icon: const Icon(Icons.people_alt_outlined),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => CourseInstructorsPage(
                          academyId: widget.academyId,
                          courseId: course['id'].toString(),
                          courseTitle: _titleOf(course),
                        ),
                      )),
                    ),
                    const Icon(Icons.chevron_left),
                  ]),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
).hasMatch(courseId) || courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                setDialogState(() => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.'); return;
              }
              final price = int.tryParse(amount.text.trim());
              final currencyCode = currency.text.trim().toUpperCase();
              if (!isFree && (price == null || price <= 0 || !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                setDialogState(() => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.'); return;
              }
              Navigator.pop(dialogContext, {
                'id': courseId,
                'title': {'ar': courseTitle, 'en': courseTitle},
                'description': {'ar': description.text.trim(), 'en': description.text.trim()},
                'academic': {'stage': stage},
                'pricing': {'isFree': isFree, 'amountMinor': isFree ? 0 : price, 'currencyCode': currencyCode},
                'levelRefs': <Map<String, dynamic>>[],
              });
            }, child: const Text('إنشاء الدورة')),
          ],
        )),
      ),
    );
    id.dispose(); title.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (draft == null || !mounted || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' + Uri.encodeComponent(widget.academyId) + '/courses');
      final response = await http.post(uri,
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'documentType': 'course', ...draft}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code'] ?? body['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء الدورة (HTTP ' + response.statusCode.toString() + ').');
      }
      if (!mounted) return;
      setState(() { _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.'; _courses = _load(); });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) {
    final value = course['title'];
    if (value is Map) return (value['ar'] ?? value['en'] ?? course['id'] ?? '—').toString();
    return (value ?? course['id'] ?? '—').toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
            ])));
            final courses = snapshot.data ?? [];
            return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
              Text('عدد البرامج: ' + courses.length.toString(), style: Theme.of(context).textTheme.titleMedium),
              if (_message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(_message!)),
              if (courses.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('لا توجد برامج في هذه الأكاديمية بعد. أنشئ أول برنامج للبدء.')),
              for (final course in courses)
                Card(child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(_titleOf(course)),
                  subtitle: Text((course['id'] ?? '').toString() + ' • ' + (course['status'] ?? 'مسودة').toString()),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CourseLevelsPage(
                    academyId: widget.academyId,
                    courseId: course['id'].toString(),
                    courseTitle: _titleOf(course),
                    canEdit: true,
                  ))),
                )),
              if (_busy) const LinearProgressIndicator(),
            ]);
          },
        ),
      ),
    );
  }
}
