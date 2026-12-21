import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../core/course_locale_profile.dart';
import '../../services/auth_service.dart';
import '../catalogue/course_levels_page.dart';
import 'course_instructors_page.dart';

typedef AcademyCoursesLoader = Future<List<Map<String, dynamic>>> Function();
typedef AcademyCourseCreator = Future<void> Function(
  Map<String, dynamic> course,
);

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({
    required this.academyId,
    this.loadCourses,
    this.createCourse,
    super.key,
  });
  final String academyId;
  final AcademyCoursesLoader? loadCourses;
  final AcademyCourseCreator? createCourse;
  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _courses;
  bool _busy = false;
  bool _courseDialogOpen = false;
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
    if (!mounted || _busy || _courseDialogOpen) return;
    _courseDialogOpen = true;
    final id = TextEditingController();
    final title = TextEditingController();
    final titleEn = TextEditingController();
    final description = TextEditingController();
    final amount = TextEditingController(text: '1000');
    final currency = TextEditingController(text: 'USD');
    bool isFree = true;
    String stage = 'professional';
    bool isLanguageCourse = false;
    String instructionLocale = 'ar';
    String targetLocale = 'tr';
    String bridgeLocale = 'en';
    final instructionLocaleCustom = TextEditingController();
    final targetLocaleCustom = TextEditingController();
    final bridgeLocaleCustom = TextEditingController();
    bool showBridgeLanguage = true;
    String resolvedLocale(
      String selected,
      TextEditingController customController,
    ) =>
        selected == 'custom' ? customController.text.trim() : selected;
    String? error;
    Future<dynamic>? dialogRouteCompleted;
    const languageOptions = <DropdownMenuItem<String>>[
      DropdownMenuItem(value: 'ar', child: Text('العربية (ar)')),
      DropdownMenuItem(value: 'tr', child: Text('التركية (tr)')),
      DropdownMenuItem(value: 'en', child: Text('الإنجليزية (en)')),
      DropdownMenuItem(value: 'fr', child: Text('الفرنسية (fr)')),
      DropdownMenuItem(value: 'de', child: Text('الألمانية (de)')),
      DropdownMenuItem(value: 'es', child: Text('الإسبانية (es)')),
      DropdownMenuItem(value: 'it', child: Text('الإيطالية (it)')),
      DropdownMenuItem(value: 'ru', child: Text('الروسية (ru)')),
      DropdownMenuItem(value: 'zh', child: Text('الصينية (zh)')),
      DropdownMenuItem(value: 'ja', child: Text('اليابانية (ja)')),
      DropdownMenuItem(value: 'ko', child: Text('الكورية (ko)')),
      DropdownMenuItem(value: 'fa', child: Text('الفارسية (fa)')),
      DropdownMenuItem(value: 'ur', child: Text('الأردية (ur)')),
      DropdownMenuItem(value: 'pt', child: Text('البرتغالية (pt)')),
      DropdownMenuItem(value: 'hi', child: Text('الهندية (hi)')),
      DropdownMenuItem(value: 'id', child: Text('الإندونيسية (id)')),
      DropdownMenuItem(value: 'custom', child: Text('أخرى — أدخل رمز BCP-47')),
    ];
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        dialogRouteCompleted = ModalRoute.of(dialogContext)?.completed;
        return Directionality(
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
            const Divider(height: 24),
            SwitchListTile(
              key: const ValueKey('course-language-profile-toggle'),
              contentPadding: EdgeInsets.zero,
              title: const Text('دورة لتعلّم اللغات'),
              subtitle: const Text('تفعيل ملف لغوي لتحديد لغة الشرح واللغة المستهدفة واللغة الوسيطة.'),
              value: isLanguageCourse,
              onChanged: (value) => setDialogState(() => isLanguageCourse = value),
            ),
            if (isLanguageCourse) ...[
              DropdownButtonFormField<String>(
                key: const ValueKey('course-instruction-locale'),
                value: instructionLocale,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'لغة الشرح / اللغة الأم',
                  border: OutlineInputBorder(),
                ),
                items: languageOptions,
                onChanged: (value) => setDialogState(
                  () => instructionLocale = value ?? instructionLocale,
                ),
              ),
              if (instructionLocale == 'custom') ...[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('course-instruction-locale-custom'),
                  controller: instructionLocaleCustom,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز لغة الشرح (مثال: he أو pt-BR)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const ValueKey('course-target-locale'),
                value: targetLocale,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'اللغة المستهدفة للتعلّم',
                  border: OutlineInputBorder(),
                ),
                items: languageOptions,
                onChanged: (value) => setDialogState(
                  () => targetLocale = value ?? targetLocale,
                ),
              ),
              if (targetLocale == 'custom') ...[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('course-target-locale-custom'),
                  controller: targetLocaleCustom,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز اللغة المستهدفة (مثال: he أو pt-BR)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const ValueKey('course-bridge-locale'),
                value: bridgeLocale,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'اللغة الوسيطة',
                  border: OutlineInputBorder(),
                ),
                items: languageOptions,
                onChanged: (value) => setDialogState(
                  () => bridgeLocale = value ?? bridgeLocale,
                ),
              ),
              if (bridgeLocale == 'custom') ...[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('course-bridge-locale-custom'),
                  controller: bridgeLocaleCustom,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز اللغة الوسيطة (مثال: he أو pt-BR)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(() {}),
                ),
              ],
              SwitchListTile(
                key: const ValueKey('course-show-bridge-language'),
                contentPadding: EdgeInsets.zero,
                title: const Text('إظهار اللغة الوسيطة للطالب'),
                value: showBridgeLanguage,
                onChanged: (value) => setDialogState(
                  () => showBridgeLanguage = value,
                ),
              ),
              Text(
                'ستظهر اللغات بهذا الترتيب: '
                '${[
                  resolvedLocale(instructionLocale, instructionLocaleCustom),
                  resolvedLocale(targetLocale, targetLocaleCustom),
                  if (showBridgeLanguage)
                    resolvedLocale(bridgeLocale, bridgeLocaleCustom),
                ].join('، ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
            ],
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
            FilledButton(
              onPressed: () {
                final courseId = id.text.trim();
                final courseTitle = title.text.trim();
                if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(courseId) ||
                    courseTitle.isEmpty || titleEn.text.trim().isEmpty) {
                  setDialogState(
                    () => error = 'أدخل رمز دورة صالحاً وعنواناً بالعربية والإنجليزية.',
                  );
                  return;
                }

                final price = int.tryParse(amount.text.trim());
                final currencyCode = currency.text.trim().toUpperCase();
                if (!isFree &&
                    (price == null ||
                        price <= 0 ||
                        !RegExp(r'^[A-Z]{3}$').hasMatch(currencyCode))) {
                  setDialogState(
                    () => error = 'أدخل سعراً موجباً ورمز عملة من ثلاثة أحرف.',
                  );
                  return;
                }

                final instructionCode =
                    resolvedLocale(instructionLocale, instructionLocaleCustom);
                final targetCode =
                    resolvedLocale(targetLocale, targetLocaleCustom);
                final bridgeCode =
                    resolvedLocale(bridgeLocale, bridgeLocaleCustom);
                const localePattern =
                    r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*
                  'id': courseId,
                  'title': {
                    'ar': courseTitle,
                    'en': titleEn.text.trim(),
                  },
                  'description': {
                    'ar': description.text.trim(),
                    'en': description.text.trim(),
                  },
                  'academic': {'stage': stage},
                  'pricing': {
                    'isFree': isFree,
                    'amountMinor': isFree ? 0 : price,
                    'currencyCode': currencyCode,
                  },
                  'levelRefs': <Map<String, dynamic>>[],
                };

                if (isLanguageCourse) {
                  courseDraft['contentDomain'] = 'language_learning';
                  courseDraft['learningProfile'] = {
                    'kind': 'language',
                    'instructionLocales': [instructionCode],
                    'targetLocales': [targetCode],
                    'bridgeLocales': [bridgeCode],
                    'visibleLanguages': [
                      instructionCode,
                      targetCode,
                      if (showBridgeLanguage) bridgeCode,
                    ],
                    'showBridgeLanguage': showBridgeLanguage,
                  };
                }

                Navigator.pop(dialogContext, courseDraft);
              },
              child: const Text('إنشاء الدورة'),
            ),
          ],
        )),
        );
      },
    );
    if (dialogRouteCompleted != null) await dialogRouteCompleted;
    await WidgetsBinding.instance.endOfFrame;
    id.dispose();
    title.dispose();
    titleEn.dispose();
    description.dispose();
    amount.dispose();
    currency.dispose();
    instructionLocaleCustom.dispose();
    targetLocaleCustom.dispose();
    bridgeLocaleCustom.dispose();
    if (mounted) {
      setState(() => _courseDialogOpen = false);
    } else {
      _courseDialogOpen = false;
      return;
    }
    if (draft == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final creator = widget.createCourse;
      if (creator != null) {
        await creator(Map<String, dynamic>.from(draft));
      } else {
        final token = await _auth.ensureAccessToken();
        if (!mounted) return;
        if (token == null || token.isEmpty) {
          throw Exception('سجّل الدخول أولاً.');
        }
        final uri = Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/courses',
        );
        final response = await http.post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'documentType': 'course', ...draft}),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 200 && response.statusCode != 201) {
          final body = response.body.isEmpty
              ? {}
              : jsonDecode(utf8.decode(response.bodyBytes));
          final code = body is Map ? body['code'] ?? body['title'] : null;
          throw Exception(
            code?.toString() ??
                'تعذر إنشاء الدورة (HTTP ${response.statusCode}).',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.';
        _courses = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) => localizedCourseValue(
        course['title'],
        courseVisibleLocales(course),
        fallback: course['id']?.toString() ?? '—',
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy || _courseDialogOpen ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () {
                setState(() {
                  _courses = _load();
                });
              }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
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
                    locales: courseVisibleLocales(course),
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
;
                if (isLanguageCourse &&
                    (!RegExp(localePattern).hasMatch(instructionCode) ||
                        !RegExp(localePattern).hasMatch(targetCode) ||
                        !RegExp(localePattern).hasMatch(bridgeCode))) {
                  setDialogState(
                    () => error =
                        'أدخل رموز لغات صحيحة بصيغة BCP-47، مثل he أو pt-BR.',
                  );
                  return;
                }
                if (isLanguageCourse &&
                    (instructionCode == targetCode ||
                        (showBridgeLanguage &&
                            (bridgeCode == instructionCode ||
                                bridgeCode == targetCode)))) {
                  setDialogState(
                    () => error = 'اختر لغة شرح ولغة مستهدفة ولغة وسيطة مختلفة.',
                  );
                  return;
                }

                final courseDraft = <String, dynamic>{
                  'id': courseId,
                  'title': {
                    'ar': courseTitle,
                    'en': titleEn.text.trim(),
                  },
                  'description': {
                    'ar': description.text.trim(),
                    'en': description.text.trim(),
                  },
                  'academic': {'stage': stage},
                  'pricing': {
                    'isFree': isFree,
                    'amountMinor': isFree ? 0 : price,
                    'currencyCode': currencyCode,
                  },
                  'levelRefs': <Map<String, dynamic>>[],
                };

                if (isLanguageCourse) {
                  courseDraft['contentDomain'] = 'language_learning';
                  courseDraft['learningProfile'] = {
                    'kind': 'language',
                    'instructionLocales': [instructionLocale],
                    'targetLocales': [targetLocale],
                    'bridgeLocales': [bridgeLocale],
                    'visibleLanguages': [
                      instructionLocale,
                      targetLocale,
                      if (showBridgeLanguage) bridgeLocale,
                    ],
                    'showBridgeLanguage': showBridgeLanguage,
                  };
                }

                Navigator.pop(dialogContext, courseDraft);
              },
              child: const Text('إنشاء الدورة'),
            ),
          ],
        )),
        );
      },
    );
    if (dialogRouteCompleted != null) await dialogRouteCompleted;
    await WidgetsBinding.instance.endOfFrame;
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (mounted) {
      setState(() => _courseDialogOpen = false);
    } else {
      _courseDialogOpen = false;
      return;
    }
    if (draft == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final creator = widget.createCourse;
      if (creator != null) {
        await creator(Map<String, dynamic>.from(draft));
      } else {
        final token = await _auth.ensureAccessToken();
        if (!mounted) return;
        if (token == null || token.isEmpty) {
          throw Exception('سجّل الدخول أولاً.');
        }
        final uri = Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/courses',
        );
        final response = await http.post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'documentType': 'course', ...draft}),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 200 && response.statusCode != 201) {
          final body = response.body.isEmpty
              ? {}
              : jsonDecode(utf8.decode(response.bodyBytes));
          final code = body is Map ? body['code'] ?? body['title'] : null;
          throw Exception(
            code?.toString() ??
                'تعذر إنشاء الدورة (HTTP ${response.statusCode}).',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.';
        _courses = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) => localizedCourseValue(
        course['title'],
        courseVisibleLocales(course),
        fallback: course['id']?.toString() ?? '—',
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy || _courseDialogOpen ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () {
                setState(() {
                  _courses = _load();
                });
              }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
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
                    locales: courseVisibleLocales(course),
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
;
                if (isLanguageCourse &&
                    (!RegExp(localePattern).hasMatch(instructionCode) ||
                        !RegExp(localePattern).hasMatch(targetCode) ||
                        !RegExp(localePattern).hasMatch(bridgeCode))) {
                  setDialogState(
                    () => error =
                        'أدخل رموز لغات صحيحة بصيغة BCP-47، مثل he أو pt-BR.',
                  );
                  return;
                }
                if (isLanguageCourse &&
                    (instructionCode == targetCode ||
                        (showBridgeLanguage &&
                            (bridgeCode == instructionCode ||
                                bridgeCode == targetCode)))) {
                  setDialogState(
                    () => error = 'اختر لغة شرح ولغة مستهدفة ولغة وسيطة مختلفة.',
                  );
                  return;
                }

                final courseDraft = <String, dynamic>{
                  'id': courseId,
                  'title': {
                    'ar': courseTitle,
                    'en': titleEn.text.trim(),
                  },
                  'description': {
                    'ar': description.text.trim(),
                    'en': description.text.trim(),
                  },
                  'academic': {'stage': stage},
                  'pricing': {
                    'isFree': isFree,
                    'amountMinor': isFree ? 0 : price,
                    'currencyCode': currencyCode,
                  },
                  'levelRefs': <Map<String, dynamic>>[],
                };

                if (isLanguageCourse) {
                  courseDraft['contentDomain'] = 'language_learning';
                  courseDraft['learningProfile'] = {
                    'kind': 'language',
                    'instructionLocales': [instructionCode],
                    'targetLocales': [targetCode],
                    'bridgeLocales': [bridgeCode],
                    'visibleLanguages': [
                      instructionCode,
                      targetCode,
                      if (showBridgeLanguage) bridgeCode,
                    ],
                    'showBridgeLanguage': showBridgeLanguage,
                  };
                }

                Navigator.pop(dialogContext, courseDraft);
              },
              child: const Text('إنشاء الدورة'),
            ),
          ],
        )),
        );
      },
    );
    if (dialogRouteCompleted != null) await dialogRouteCompleted;
    await WidgetsBinding.instance.endOfFrame;
    id.dispose();
    title.dispose();
    titleEn.dispose();
    description.dispose();
    amount.dispose();
    currency.dispose();
    instructionLocaleCustom.dispose();
    targetLocaleCustom.dispose();
    bridgeLocaleCustom.dispose();
    if (mounted) {
      setState(() => _courseDialogOpen = false);
    } else {
      _courseDialogOpen = false;
      return;
    }
    if (draft == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final creator = widget.createCourse;
      if (creator != null) {
        await creator(Map<String, dynamic>.from(draft));
      } else {
        final token = await _auth.ensureAccessToken();
        if (!mounted) return;
        if (token == null || token.isEmpty) {
          throw Exception('سجّل الدخول أولاً.');
        }
        final uri = Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/courses',
        );
        final response = await http.post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'documentType': 'course', ...draft}),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 200 && response.statusCode != 201) {
          final body = response.body.isEmpty
              ? {}
              : jsonDecode(utf8.decode(response.bodyBytes));
          final code = body is Map ? body['code'] ?? body['title'] : null;
          throw Exception(
            code?.toString() ??
                'تعذر إنشاء الدورة (HTTP ${response.statusCode}).',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.';
        _courses = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) => localizedCourseValue(
        course['title'],
        courseVisibleLocales(course),
        fallback: course['id']?.toString() ?? '—',
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy || _courseDialogOpen ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () {
                setState(() {
                  _courses = _load();
                });
              }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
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
                    locales: courseVisibleLocales(course),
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
;
                if (isLanguageCourse &&
                    (!RegExp(localePattern).hasMatch(instructionCode) ||
                        !RegExp(localePattern).hasMatch(targetCode) ||
                        !RegExp(localePattern).hasMatch(bridgeCode))) {
                  setDialogState(
                    () => error =
                        'أدخل رموز لغات صحيحة بصيغة BCP-47، مثل he أو pt-BR.',
                  );
                  return;
                }
                if (isLanguageCourse &&
                    (instructionCode == targetCode ||
                        (showBridgeLanguage &&
                            (bridgeCode == instructionCode ||
                                bridgeCode == targetCode)))) {
                  setDialogState(
                    () => error = 'اختر لغة شرح ولغة مستهدفة ولغة وسيطة مختلفة.',
                  );
                  return;
                }

                final courseDraft = <String, dynamic>{
                  'id': courseId,
                  'title': {
                    'ar': courseTitle,
                    'en': titleEn.text.trim(),
                  },
                  'description': {
                    'ar': description.text.trim(),
                    'en': description.text.trim(),
                  },
                  'academic': {'stage': stage},
                  'pricing': {
                    'isFree': isFree,
                    'amountMinor': isFree ? 0 : price,
                    'currencyCode': currencyCode,
                  },
                  'levelRefs': <Map<String, dynamic>>[],
                };

                if (isLanguageCourse) {
                  courseDraft['contentDomain'] = 'language_learning';
                  courseDraft['learningProfile'] = {
                    'kind': 'language',
                    'instructionLocales': [instructionLocale],
                    'targetLocales': [targetLocale],
                    'bridgeLocales': [bridgeLocale],
                    'visibleLanguages': [
                      instructionLocale,
                      targetLocale,
                      if (showBridgeLanguage) bridgeLocale,
                    ],
                    'showBridgeLanguage': showBridgeLanguage,
                  };
                }

                Navigator.pop(dialogContext, courseDraft);
              },
              child: const Text('إنشاء الدورة'),
            ),
          ],
        )),
        );
      },
    );
    if (dialogRouteCompleted != null) await dialogRouteCompleted;
    await WidgetsBinding.instance.endOfFrame;
    id.dispose(); title.dispose(); titleEn.dispose(); description.dispose(); amount.dispose(); currency.dispose();
    if (mounted) {
      setState(() => _courseDialogOpen = false);
    } else {
      _courseDialogOpen = false;
      return;
    }
    if (draft == null || _busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final creator = widget.createCourse;
      if (creator != null) {
        await creator(Map<String, dynamic>.from(draft));
      } else {
        final token = await _auth.ensureAccessToken();
        if (!mounted) return;
        if (token == null || token.isEmpty) {
          throw Exception('سجّل الدخول أولاً.');
        }
        final uri = Uri.parse(
          '$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/courses',
        );
        final response = await http.post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'documentType': 'course', ...draft}),
        ).timeout(const Duration(seconds: 20));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode != 200 && response.statusCode != 201) {
          final body = response.body.isEmpty
              ? {}
              : jsonDecode(utf8.decode(response.bodyBytes));
          final code = body is Map ? body['code'] ?? body['title'] : null;
          throw Exception(
            code?.toString() ??
                'تعذر إنشاء الدورة (HTTP ${response.statusCode}).',
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء الدورة. أضف مستوياتها ودروسها من قائمة البرامج.';
        _courses = _load();
      });
    } catch (e) {
      if (mounted) setState(() => _message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleOf(Map<String, dynamic> course) => localizedCourseValue(
        course['title'],
        courseVisibleLocales(course),
        fallback: course['id']?.toString() ?? '—',
      );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('برامج ودورات الأكاديمية'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _busy ? null : () => setState(() => _courses = _load()), icon: const Icon(Icons.refresh)),
        ]),
        floatingActionButton: FloatingActionButton.extended(onPressed: _busy || _courseDialogOpen ? null : _createCourse, icon: const Icon(Icons.add), label: const Text('برنامج جديد')),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _courses,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
            if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snapshot.error.toString().replaceFirst('Exception: ', ''), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () {
                setState(() {
                  _courses = _load();
                });
              }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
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
                    locales: courseVisibleLocales(course),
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
