import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _creatorApiBase = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

class CreatorWorkspacePage extends StatefulWidget {
  const CreatorWorkspacePage({super.key});

  @override
  State<CreatorWorkspacePage> createState() => _CreatorWorkspacePageState();
}

class _CreatorWorkspacePageState extends State<CreatorWorkspacePage> {
  static const _storage = FlutterSecureStorage();
  final _displayName = TextEditingController();
  final _biography = TextEditingController();
  final _countryCode = TextEditingController(text: 'SY');
  final _timeZone = TextEditingController(text: 'Asia/Damascus');
  final _publicSlug = TextEditingController();
  final _courseId = TextEditingController(text: 'my-first-course');
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _courseDescriptionAr = TextEditingController();
  final _courseDescriptionEn = TextEditingController();
  final _subjectId = TextEditingController(text: 'general');
  final _languages = TextEditingController(text: 'ar,en');
  final _creatorTypes = TextEditingController(text: 'independent_teacher');
  String _stage = 'professional';
  String _delivery = 'self_paced';
  bool _busy = false;
  String? _error;
  String? _notice;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _workspace;
  List<Map<String, dynamic>> _courses = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _displayName, _biography, _countryCode, _timeZone, _publicSlug,
      _courseId, _courseTitleAr, _courseTitleEn, _courseDescriptionAr,
      _courseDescriptionEn, _subjectId, _languages, _creatorTypes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return token;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final token = await _token();
    final uri = Uri.parse('$_creatorApiBase$path');
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    switch (method) {
      case 'GET':
        return http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      case 'POST':
        return http.post(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(const Duration(seconds: 20));
      default:
        throw ArgumentError('Unsupported request method');
    }
  }

  Map<String, dynamic> _decodeObject(http.Response response) {
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final responses = await Future.wait([
        _send('GET', '/api/v1/educator/profile'),
        _send('GET', '/api/v1/creator/workspace'),
        _send('GET', '/api/v1/creator/courses'),
      ]);
      if (!mounted) return;
      final profileResponse = responses[0];
      final workspaceResponse = responses[1];
      final coursesResponse = responses[2];
      if (profileResponse.statusCode == 200) {
        _profile = _decodeObject(profileResponse);
        _displayName.text = _profile?['displayName']?.toString() ?? _displayName.text;
        _biography.text = _profile?['biography']?.toString() ?? _biography.text;
      }
      if (workspaceResponse.statusCode == 200) {
        _workspace = _decodeObject(workspaceResponse);
        _publicSlug.text = _workspace?['publicSlug']?.toString() ?? _publicSlug.text;
        final types = _workspace?['creatorTypes'];
        if (types is List) _creatorTypes.text = types.join(',');
      }
      if (coursesResponse.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(coursesResponse.bodyBytes));
        if (decoded is List) {
          _courses = decoded.whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item)).toList();
        }
      }
      final serverErrors = [
        profileResponse, workspaceResponse, coursesResponse,
      ].where((response) => response.statusCode >= 500).toList();
      if (serverErrors.isNotEmpty) {
        throw Exception('الخادم غير متاح مؤقتاً (HTTP ${serverErrors.first.statusCode}).');
      }
    } catch (error) {
      if (mounted) _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
      if (mounted) {
        setState(() => _notice = success);
        await _load();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveProfile() => _run(() async {
    final response = await _send('POST', '/api/v1/educator/profile', body: {
      'displayName': _displayName.text.trim(),
      'biography': _biography.text.trim(),
      'countryCode': _countryCode.text.trim().toUpperCase(),
      'timeZone': _timeZone.text.trim(),
      'languages': _languages.text.split(',').map((value) => value.trim())
          .where((value) => value.isNotEmpty).toList(),
      'teachingModes': ['online'],
      'experienceYears': 0,
      'publicProfile': true,
      'categoryCodes': [],
    });
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر حفظ ملف المدرس (HTTP ${response.statusCode}): ${response.body}');
    }
    _profile = _decodeObject(response);
  }, 'تم حفظ ملف المدرس.');

  Future<void> _createWorkspace() => _run(() async {
    final response = await _send('POST', '/api/v1/creator/workspace', body: {
      'publicSlug': _publicSlug.text.trim().toLowerCase(),
      'creatorTypes': _creatorTypes.text.split(',').map((value) => value.trim())
          .where((value) => value.isNotEmpty).toList(),
    });
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر إنشاء مساحة المنشئ (HTTP ${response.statusCode}): ${response.body}');
    }
    _workspace = _decodeObject(response);
  }, 'تم إرسال مساحة المنشئ للمراجعة. ستتمكن من إنشاء الدورات بعد تفعيلها.');

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim().toLowerCase();
    final titleAr = _courseTitleAr.text.trim();
    final titleEn = _courseTitleEn.text.trim();
    if (id.isEmpty || titleAr.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل معرّف الدورة وعنوانها بالعربية والإنجليزية.');
    }
    final document = <String, dynamic>{
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id,
      'title': {'ar': titleAr, 'en': titleEn},
      'description': {
        'ar': _courseDescriptionAr.text.trim(),
        'en': _courseDescriptionEn.text.trim(),
      },
      'academic': {
        'stage': _stage,
        'subjectId': _subjectId.text.trim().isEmpty ? 'general' : _subjectId.text.trim(),
      },
      'delivery': {'mode': _delivery},
      'status': 'draft',
      'visibility': 'private',
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'contentVersion': 1,
      'provenance': {
        'license': 'all-rights-reserved',
        'reviewStatus': 'needs_review',
      },
    };
    final response = await _send('POST', '/api/v1/creator/courses',
        body: {'courseDocument': document});
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر إنشاء الدورة (HTTP ${response.statusCode}): ${response.body}');
    }
  }, 'تم إنشاء مسودة الدورة في مساحة المدرس.');

  Future<void> _submitCourse(String id) => _run(() async {
    final response = await _send('POST', '/api/v1/creator/courses/$id/submit');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر إرسال الدورة للمراجعة (HTTP ${response.statusCode}): ${response.body}');
    }
  }, 'تم إرسال الدورة إلى المراجعة الأكاديمية.');

  @override
  Widget build(BuildContext context) {
    final workspaceStatus = _workspace?['status']?.toString() ?? 'غير منشأة';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة المدرس والمنشئ المستقل'),
          actions: [
            IconButton(onPressed: _busy ? null : _load,
                tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _busy && _profile == null && _workspace == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('حالة مساحة المنشئ', style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text('الحالة: $workspaceStatus'),
                        const Text('يمكنك امتلاك حساب طالب ومدرس ومنشئ محتوى في الحساب نفسه.'),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _sectionTitle(context, '1. الملف المهني'),
                  _field(_displayName, 'الاسم الظاهر'),
                  _field(_biography, 'نبذة تعريفية', maxLines: 3),
                  Row(children: [
                    Expanded(child: _field(_countryCode, 'رمز البلد')),
                    const SizedBox(width: 12),
                    Expanded(child: _field(_timeZone, 'المنطقة الزمنية')),
                  ]),
                  _field(_languages, 'اللغات (افصل بينها بفاصلة)'),
                  FilledButton.icon(
                    onPressed: _busy ? null : _saveProfile,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('حفظ الملف المهني'),
                  ),
                  const SizedBox(height: 24),
                  _sectionTitle(context, '2. مساحة مستقلة عن المؤسسات'),
                  _field(_publicSlug, 'الرابط العام (مثال: ahmad-math)'),
                  _field(_creatorTypes, 'أنواع المنشئ (مفصولة بفواصل)'),
                  FilledButton.icon(
                    onPressed: _busy || _workspace != null ? null : _createWorkspace,
                    icon: const Icon(Icons.add_business_outlined),
                    label: const Text('إنشاء مساحة المنشئ'),
                  ),
                  const SizedBox(height: 24),
                  _sectionTitle(context, '3. إنشاء دورة مستقلة'),
                  _field(_courseId, 'معرّف الدورة (أحرف إنجليزية وأرقام وشرطة)'),
                  _field(_courseTitleAr, 'عنوان الدورة بالعربية'),
                  _field(_courseTitleEn, 'عنوان الدورة بالإنجليزية'),
                  _field(_courseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 2),
                  _field(_courseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 2),
                  _field(_subjectId, 'رمز التخصص'),
                  DropdownButtonFormField<String>(
                    value: _stage,
                    decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                    items: const [
                      DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                      DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                      DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                      DropdownMenuItem(value: 'professional', child: Text('التدريب المهني')),
                    ],
                    onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _delivery,
                    decoration: const InputDecoration(labelText: 'طريقة تقديم الدورة'),
                    items: const [
                      DropdownMenuItem(value: 'self_paced', child: Text('تعلم ذاتي')),
                      DropdownMenuItem(value: 'instructor_led', child: Text('بإشراف مدرس')),
                      DropdownMenuItem(value: 'blended', child: Text('تعلم مدمج')),
                      DropdownMenuItem(value: 'live_online', child: Text('تعليم مباشر عبر الإنترنت')),
                    ],
                    onChanged: _busy ? null : (value) => setState(() => _delivery = value ?? _delivery),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy || workspaceStatus != 'active' ? null : _createCourse,
                    icon: const Icon(Icons.library_add_outlined),
                    label: const Text('إنشاء مسودة الدورة'),
                  ),
                  if (workspaceStatus != 'active')
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('إنشاء الدورات يتاح بعد مراجعة مساحة المنشئ وتفعيلها من الإدارة.'),
                    ),
                  const SizedBox(height: 24),
                  _sectionTitle(context, 'دوراتي'),
                  if (_courses.isEmpty)
                    const Text('لا توجد دورات بعد.')
                  else
                    ..._courses.map((course) => Card(
                      child: ListTile(
                        title: Text(course['title']?.toString() ?? 'دورة بلا عنوان'),
                        subtitle: Text('الحالة: ${course['status'] ?? ''} • الإصدار: ${course['version'] ?? 1}'),
                        trailing: course['status'] == 'draft'
                            ? IconButton(
                                tooltip: 'إرسال للمراجعة',
                                onPressed: _busy ? null : () => _submitCourse(course['id'].toString()),
                                icon: const Icon(Icons.send_outlined),
                              )
                            : const Icon(Icons.hourglass_top),
                      ),
                    )),
                  if (_notice != null) ...[
                    const SizedBox(height: 16),
                    Text(_notice!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _field(TextEditingController controller, String label, {int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );
}
