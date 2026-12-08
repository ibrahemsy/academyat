import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _adminCourseReviewStorage = FlutterSecureStorage();

bool isSafeAdminContentIdentifier(String value) =>
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$').hasMatch(value);

bool isTerminalAdminRefreshFailure(int statusCode) => statusCode == 401;

Object? _deepFreezeJson(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key.toString(): _deepFreezeJson(entry.value),
    });
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_deepFreezeJson));
  }
  return value;
}

List<Map<String, dynamic>> parseAdminCourseCatalog(Object? value) {
  if (value is! Map<String, dynamic> || value['courses'] is! List) {
    throw const FormatException('صيغة فهرس المقررات غير صحيحة.');
  }
  final result = <Map<String, dynamic>>[];
  final identities = <String>{};
  for (final item in value['courses'] as List) {
    if (item is! Map) {
      throw const FormatException('يحتوي فهرس المقررات على سجل غير صالح.');
    }
    final course = Map<String, dynamic>.from(item);
    final id = course['id'];
    if (id is! String || !isSafeAdminContentIdentifier(id)) {
      throw const FormatException('توجد دورة بمعرّف فارغ أو غير صالح في الفهرس.');
    }
    final academyId = course['academyId'];
    if (academyId != null &&
        (academyId is! String || !isSafeAdminContentIdentifier(academyId))) {
      throw const FormatException('يحتوي المقرر على معرّف أكاديمية غير صالح.');
    }
    final identity = '${academyId ?? ''}::$id';
    if (!identities.add(identity)) {
      throw const FormatException('توجد دورة مكررة ضمن الأكاديمية نفسها.');
    }
    result.add(_deepFreezeJson(course) as Map<String, dynamic>);
  }
  return List.unmodifiable(result);
}

Map<String, String> parseAdminAcademyTitles(Object? value) {
  if (value == null) return const {};
  if (value is! List) {
    throw const FormatException('صيغة قائمة الأكاديميات غير صحيحة.');
  }
  final result = <String, String>{};
  for (final item in value) {
    if (item is! Map) {
      throw const FormatException('تحتوي قائمة الأكاديميات على سجل غير صالح.');
    }
    final id = item['id'];
    if (id is! String || !isSafeAdminContentIdentifier(id) || result.containsKey(id)) {
      throw const FormatException('يوجد معرّف أكاديمية فارغ أو مكرر.');
    }
    final title = item['title'];
    var label = id;
    if (title is String && title.trim().isNotEmpty) {
      label = title.trim();
    } else if (title is Map) {
      final ar = title['ar'];
      final en = title['en'];
      if (ar is String && ar.trim().isNotEmpty) {
        label = ar.trim();
      } else if (en is String && en.trim().isNotEmpty) {
        label = en.trim();
      }
    }
    result[id] = label;
  }
  return Map.unmodifiable(result);
}
List<Map<String, dynamic>> parseAdminLevelLessons(Object? value) {
  if (value is! Map<String, dynamic> || value['units'] is! List) {
    throw const FormatException('صيغة مستوى الدورة غير صحيحة.');
  }
  final lessons = <Map<String, dynamic>>[];
  final ids = <String>{};
  for (final unit in value['units'] as List) {
    if (unit is! Map || unit['lessons'] is! List) {
      throw const FormatException('تحتوي الوحدة على بنية دروس غير صحيحة.');
    }
    for (final item in unit['lessons'] as List) {
      if (item is! Map) {
        throw const FormatException('يحتوي المستوى على درس غير صالح.');
      }
      final lesson = Map<String, dynamic>.from(item);
      final id = lesson['id'];
      if (id is! String ||
          !isSafeAdminContentIdentifier(id) ||
          !ids.add(id)) {
        throw const FormatException('يوجد درس بمعرّف فارغ أو مكرر أو غير صالح.');
      }
      lessons.add(_deepFreezeJson({
        ...lesson,
        '_unitTitle': unit['title'],
      }) as Map<String, dynamic>);
    }
  }
  return List.unmodifiable(lessons);
}

Map<String, dynamic> buildAdminLessonRevision(
  Map<String, dynamic> source, {
  required String arabicTitle,
  required String arabicContent,
}) {
  if (arabicTitle.trim().isEmpty || arabicContent.trim().isEmpty) {
    throw const FormatException('عنوان الدرس ومحتواه مطلوبان.');
  }
  final lesson = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(source)) as Map,
  );
  final title = Map<String, dynamic>.from(
    lesson['title'] is Map
        ? lesson['title'] as Map
        : <String, dynamic>{},
  )..['ar'] = arabicTitle.trim();
  final content = Map<String, dynamic>.from(
    lesson['content'] is Map
        ? lesson['content'] as Map
        : <String, dynamic>{},
  );
  final blocks = (content['blocks'] is List
          ? content['blocks'] as List
          : <dynamic>[])
      .map((item) => item is Map
          ? Map<String, dynamic>.from(item)
          : <String, dynamic>{})
      .toList();
  // Match the API's persisted-document policy: revise the first existing
  // Arabic text block, falling back to the first text block only when the
  // lesson has no Arabic text yet. This avoids attaching Arabic to an
  // English-only block when a later Arabic block already exists.
  final textIndex = blocks.indexWhere((block) {
    final text = block['text'];
    final arabic = text is Map ? text['ar'] : null;
    return arabic is String && arabic.trim().isNotEmpty;
  });
  final fallbackTextIndex = textIndex < 0
      ? blocks.indexWhere((block) => block['text'] is Map)
      : textIndex;

  if (fallbackTextIndex < 0) {
    blocks.add({
      'type': 'text',
      'text': {'ar': arabicContent.trim()},
    });
  } else {
    final block = blocks[fallbackTextIndex];
    final text = Map<String, dynamic>.from(block['text'] as Map)
      ..['ar'] = arabicContent.trim();
    block['text'] = text;
  }
  content['blocks'] = blocks;
  lesson['title'] = title;
  lesson['content'] = content;
  lesson['reviewStatus'] = 'needs_review';
  return lesson;
}

String? adminLessonArabicPreview(Map<String, dynamic> lesson) {
  final content = lesson['content'];
  if (content is! Map || content['blocks'] is! List) return null;
  final blocks = (content['blocks'] as List).whereType<Map>();
  for (final block in blocks) {
    final value = block['text'];
    if (value is! Map) continue;
    final arabic = value['ar'];
    if (arabic is String && arabic.trim().isNotEmpty) return arabic.trim();
  }
  for (final block in blocks) {
    final value = block['text'];
    if (value is! Map) continue;
    final english = value['en'];
    if (english is String && english.trim().isNotEmpty) return english.trim();
    if (value.values.any((item) => item is String && item.trim().isNotEmpty)) {
      final first = value.values.firstWhere(
        (item) => item is String && item.trim().isNotEmpty,
      );
      return (first as String).trim();
    }
  }
  return null;
}

String adminCourseReviewStatus(Map<String, dynamic> course) {
  final direct = course['reviewStatus'];
  if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  final provenance = course['provenance'];
  final nested = provenance is Map ? provenance['reviewStatus'] : null;
  if (nested is String && nested.trim().isNotEmpty) return nested.trim();
  return 'needs_review';
}

bool isPendingAdminCourseReview(Map<String, dynamic> course) {
  // A missing reviewStatus must not turn every draft or legacy catalogue
  // entry into a pending review. Count only an explicit review-state field.
  final direct = course['reviewStatus'];
  final provenance = course['provenance'];
  final nested = provenance is Map ? provenance['reviewStatus'] : null;
  final status = direct is String && direct.trim().isNotEmpty
      ? direct.trim()
      : nested is String
          ? nested.trim()
          : null;
  return status == 'needs_review' || status == 'in_review';
}

String adminCourseSearchText(
  Map<String, dynamic> course, {
  String? academyTitle,
}) {
  final values = <String>[
    course['id']?.toString() ?? '',
    course['academyId']?.toString() ?? '',
    academyTitle ?? '',
  ];
  for (final field in ['title', 'description']) {
    final value = course[field];
    if (value is String) {
      values.add(value);
    } else if (value is Map) {
      for (final locale in ['ar', 'en']) {
        final localized = value[locale];
        if (localized is String) values.add(localized);
      }
    }
  }
  return values.join(' ').toLowerCase();
}

class AdminCourseReviewPage extends StatefulWidget {
  const AdminCourseReviewPage({super.key, required this.baseUrl});

  final String baseUrl;

  @override
  State<AdminCourseReviewPage> createState() => _AdminCourseReviewPageState();
}

class _AdminCourseReviewPageState extends State<AdminCourseReviewPage> {
  List<Map<String, dynamic>> _courses = const [];
  Map<String, String> _academyTitles = const {};
  bool _loading = false;
  String? _error;
  String _query = '';
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String?>? _refreshInFlight;

  /// Refresh tokens are single-use and rotated by the API. Coalesce concurrent
  /// refresh attempts so parallel 401 responses cannot race the same token.
  Future<String?> _refreshAccessToken() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final pending = _performRefreshAccessToken();
    _refreshInFlight = pending;
    return pending.whenComplete(() {
      if (identical(_refreshInFlight, pending)) {
        _refreshInFlight = null;
      }
    });
  }

  Future<String?> _performRefreshAccessToken() async {
    final refreshToken =
        await _adminCourseReviewStorage.read(key: 'refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) return null;
    try {
      final response = await http.post(
        Uri.parse('${widget.baseUrl}/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': refreshToken}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        // Only an explicit invalid-token response ends the session. Rate limits,
        // server outages and gateway errors must not destroy a valid refresh token.
        if (isTerminalAdminRefreshFailure(response.statusCode)) {
          await _adminCourseReviewStorage.delete(key: 'access_token');
          await _adminCourseReviewStorage.delete(key: 'refresh_token');
        }
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('استجابة تجديد الجلسة غير صحيحة.');
      }
      final accessToken = decoded['accessToken'];
      final replacement = decoded['refreshToken'];
      if (accessToken is! String ||
          accessToken.isEmpty ||
          replacement is! String ||
          replacement.isEmpty) {
        await _adminCourseReviewStorage.delete(key: 'access_token');
        await _adminCourseReviewStorage.delete(key: 'refresh_token');
        return null;
      }
      await _adminCourseReviewStorage.write(
        key: 'access_token',
        value: accessToken,
      );
      await _adminCourseReviewStorage.write(
        key: 'refresh_token',
        value: replacement,
      );
      return accessToken;
    } catch (_) {
      // A temporary network failure must not erase a still-valid refresh token.
      return null;
    }
  }

  Future<String> _token() async {
    final token = await _adminCourseReviewStorage.read(key: 'access_token');
    if (token != null && token.isNotEmpty) return token;
    final refreshed = await _refreshAccessToken();
    if (refreshed != null) return refreshed;
    throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
  }

  Future<http.Response> _authorizedRequest(
    Future<http.Response> Function(String token) send,
  ) async {
    var token = await _token();
    var response = await send(token).timeout(const Duration(seconds: 25));
    if (response.statusCode == 401) {
      final refreshed = await _refreshAccessToken();
      if (refreshed != null) {
        token = refreshed;
        response = await send(token).timeout(const Duration(seconds: 25));
      }
    }
    return response;
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/catalog/courses'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل فهرس المقررات (HTTP ${response.statusCode}).');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('استجابة فهرس المقررات غير صحيحة.');
      }
      final courses = parseAdminCourseCatalog(decoded);
      final academies = parseAdminAcademyTitles(decoded['academies']);
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _academyTitles = Map.unmodifiable(academies);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _localized(Object? value) {
    if (value is String) return value;
    if (value is Map) {
      final ar = value['ar'];
      final en = value['en'];
      if (ar is String && ar.trim().isNotEmpty) return ar;
      if (en is String && en.trim().isNotEmpty) return en;
    }
    return null;
  }

  String _stateLabel(Object? value) => switch (value?.toString()) {
    'published' => 'منشور',
    'draft' => 'مسودة',
    'review' => 'قيد المراجعة',
    'approved' => 'معتمد',
    'needs_review' => 'بانتظار المراجعة',
    'in_review' => 'قيد التدقيق',
    'rejected' => 'مرفوض',
    'public' => 'عام',
    'private' => 'خاص',
    _ => value?.toString() ?? 'غير محدد',
  };

  List<Map<String, dynamic>> get _visibleCourses {
    final query = _query.trim().toLowerCase();
    return _courses.where((course) {
      final status = course['status']?.toString() ?? 'draft';
      final matchesFilter = switch (_filter) {
        'pending' => isPendingAdminCourseReview(course),
        'published' => status == 'published',
        'draft' => status == 'draft',
        _ => true,
      };
      final searchText = adminCourseSearchText(
        course,
        academyTitle: _academyTitles[course['academyId']?.toString()],
      );
      final matchesQuery = query.isEmpty || searchText.contains(query);
      return matchesFilter && matchesQuery;
    }).toList(growable: false);
  }

  Future<void> _editLesson(
    Map<String, dynamic> course,
    String levelId,
    Map<String, dynamic> levelDocument,
    Map<String, dynamic> lesson,
  ) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    final lessonId = lesson['id']?.toString() ?? '';
    if (![academyId, courseId, levelId, lessonId].every(isSafeAdminContentIdentifier)) return;

    final titleController = TextEditingController(
      text: _localized(lesson['title']) ?? '',
    );
    final bodyController = TextEditingController(
      text: _lessonPreview(lesson) ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الدرس'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'عنوان الدرس بالعربية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bodyController,
                    minLines: 8,
                    maxLines: 16,
                    decoration: const InputDecoration(
                      labelText: 'المحتوى النصي بالعربية',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يحافظ الحفظ على بقية بيانات الدرس والوسائط والاختبارات، ويزيد إصدار المستوى. لا يؤدي إلى نشر الدرس.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حفظ التعديلات'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) {
      titleController.dispose();
      bodyController.dispose();
      return;
    }
    if (titleController.text.trim().isEmpty ||
        bodyController.text.trim().isEmpty) {
      titleController.dispose();
      bodyController.dispose();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أدخل عنوان الدرس ومحتواه قبل الحفظ.')),
        );
      }
      return;
    }

    try {
      final replacement = buildAdminLessonRevision(
        lesson,
        arabicTitle: titleController.text,
        arabicContent: bodyController.text,
      );
      final expectedVersion = levelDocument['version'];
      if (expectedVersion is! int || expectedVersion < 1) {
        throw const FormatException(
          'تعذر تحديد إصدار المستوى الحالي؛ أعد تحميل المستوى قبل الحفظ.',
        );
      }
      final requestUri = Uri.parse(
        '${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}/levels/${Uri.encodeComponent(levelId)}/lessons/${Uri.encodeComponent(lessonId)}',
      );
      final requestBody = jsonEncode({
        'document': replacement,
        'expectedVersion': expectedVersion,
      });
      final response = await _authorizedRequest((token) => http.put(
        requestUri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: requestBody,
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر حفظ الدرس (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الدرس وإعادته إلى قائمة المراجعة.')),
      );
      await _showLevelDetails(course, {
        ...levelDocument,
        'version': (levelDocument['version'] is int
                ? levelDocument['version'] as int
                : 1) +
            1,
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    } finally {
      titleController.dispose();
      bodyController.dispose();
    }
  }

  Future<void> _showLevelDetails(
    Map<String, dynamic> course,
    Map levelRef,
  ) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    final levelId = levelRef['id']?.toString() ?? '';
    if (![academyId, courseId, levelId].every(isSafeAdminContentIdentifier)) return;
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}/levels/${Uri.encodeComponent(levelId)}'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map<String, dynamic>) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل المستوى (HTTP ${response.statusCode}).');
      }
      final lessons = parseAdminLevelLessons(decoded);
      if (!mounted) return;
      final pending = lessons.where((lesson) =>
          isPendingAdminCourseReview(lesson)).length;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .82,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(_localized(decoded['title']) ??
                        _localized(levelRef['title']) ?? levelId,
                        style: Theme.of(context).textTheme.titleLarge),
                    Text('الحالة: ${_stateLabel(decoded['status'])} · المراجعة: ${_stateLabel(adminCourseReviewStatus(decoded))} · الإصدار: ${decoded['version'] ?? 1}'),
                    Text('الدروس: ${lessons.length} · بانتظار المراجعة: $pending'),
                    const Divider(height: 28),
                    if (lessons.isEmpty)
                      const Text('لا توجد دروس في هذا المستوى.'),
                    for (final lesson in lessons)
                      Card(
                        child: ExpansionTile(
                          leading: Icon(_reviewIcon(lesson)),
                          title: Text(_localized(lesson['title']) ??
                              lesson['id'].toString()),
                          subtitle: Text(
                            '${_localized(lesson['_unitTitle']) ?? 'وحدة'} · ${_stateLabel(lesson['status'])} · ${_stateLabel(adminCourseReviewStatus(lesson))}',
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                'المدة التقديرية: ${lesson['estimatedMinutes'] ?? 'غير محددة'} دقيقة',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(_lessonPreview(lesson) ??
                                'لا يوجد محتوى نصي للمعاينة.'),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  _editLesson(
                                    course,
                                    levelId,
                                    Map<String, dynamic>.from(decoded),
                                    Map<String, dynamic>.from(lesson)
                                      ..remove('_unitTitle'),
                                  );
                                },
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('تحرير الدرس'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'المعاينة لا تغيّر حالة الدرس ولا تنشره. يجب مراجعة النص والوسائط والاختبارات قبل الاعتماد.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    }
  }

  String? _lessonPreview(Map<String, dynamic> lesson) =>
      adminLessonArabicPreview(lesson);

  IconData _reviewIcon(Map<String, dynamic> item) =>
      switch (adminCourseReviewStatus(item)) {
        'approved' => Icons.verified_outlined,
        'rejected' => Icons.block_outlined,
        'in_review' => Icons.rate_review_outlined,
        'needs_review' => Icons.pending_actions_outlined,
        _ => Icons.info_outline,
      };

  Future<void> _showCourseDetails(Map<String, dynamic> course) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    if (![academyId, courseId].every(isSafeAdminContentIdentifier)) return;
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل تفاصيل الدورة (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      final document = Map<String, dynamic>.from(decoded);
      final levels = document['levelRefs'] is List
          ? (document['levelRefs'] as List).whereType<Map>().toList()
          : <Map>[];
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .78,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(_localized(document['title']) ?? courseId,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text('معرّف الدورة: $courseId'),
                    Text('الأكاديمية: ${_academyTitles[academyId] ?? academyId}'),
                    Text('الحالة: ${_stateLabel(document['status'])}'),
                    Text('الظهور: ${_stateLabel(document['visibility'])}'),
                    Text('المراجعة: ${_stateLabel(adminCourseReviewStatus(document))}'),
                    Text('إصدار المحتوى: ${document['contentVersion'] ?? 1}'),
                    const Divider(height: 28),
                    Text('المستويات (${levels.length})',
                        style: Theme.of(context).textTheme.titleMedium),
                    if (levels.isEmpty)
                      const ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('لا توجد مستويات مرتبطة بهذه الدورة.'),
                      ),
                    for (final level in levels)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(_localized(level['title']) ??
                            level['id']?.toString() ?? 'مستوى'),
                        subtitle: Text(
                          'الحالة: ${_stateLabel(level['status'])} · المراجعة: ${_stateLabel(adminCourseReviewStatus(Map<String, dynamic>.from(level)))}',
                        ),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () {
                          Navigator.of(context).pop();
                          _showLevelDetails(course, level);
                        },
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'هذه شاشة مراجعة وقراءة فقط. لا يتم اعتماد أو نشر أي محتوى تلقائياً؛ يجب استكمال مراجعة المستويات والدروس قبل إتاحتها للطلاب.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleCourses;
    final pending = _courses.where(isPendingAdminCourseReview).length;
    final published = _courses.where((course) =>
        course['status']?.toString() == 'published').length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراجعة المقررات'),
          actions: [
            IconButton(
              tooltip: 'تحديث الفهرس',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading && _courses.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _courses.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 42),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _SummaryChip(label: 'إجمالي المقررات', value: _courses.length),
                          _SummaryChip(label: 'بانتظار المراجعة', value: pending),
                          _SummaryChip(label: 'منشور', value: published),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        onChanged: (value) => setState(() => _query = value),
                        decoration: const InputDecoration(
                          labelText: 'بحث عن مقرر أو معرّف',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: _filter,
                        decoration: const InputDecoration(
                          labelText: 'تصفية المقررات',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('جميع المقررات')),
                          DropdownMenuItem(value: 'pending', child: Text('بانتظار المراجعة')),
                          DropdownMenuItem(value: 'draft', child: Text('المسودات')),
                          DropdownMenuItem(value: 'published', child: Text('المنشورة')),
                        ],
                        onChanged: (value) =>
                            setState(() => _filter = value ?? 'all'),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(_error!, style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        )),
                      ],
                      const SizedBox(height: 12),
                      Text('النتائج: ${visible.length}',
                          style: Theme.of(context).textTheme.titleMedium),
                      if (visible.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('لا توجد مقررات مطابقة للفلاتر.'),
                        ),
                      for (final course in visible)
                        Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              child: Icon(Icons.menu_book_outlined),
                            ),
                            title: Text(_localized(course['title']) ??
                                course['id'].toString()),
                            subtitle: Text(
                              '${_academyTitles[course['academyId']?.toString()] ?? course['academyId'] ?? 'أكاديمية غير محددة'}'
                              ' · ${_stateLabel(course['status'])}'
                              ' · ${_stateLabel(adminCourseReviewStatus(course))}',
                            ),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => _showCourseDetails(course),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Chip(
    avatar: const Icon(Icons.assessment_outlined, size: 18),
    label: Text('$label: $value'),
  );
}
).hasMatch(value);

bool isTerminalAdminRefreshFailure(int statusCode) => statusCode == 401;

Object? _deepFreezeJson(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries)
        entry.key.toString(): _deepFreezeJson(entry.value),
    });
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_deepFreezeJson));
  }
  return value;
}

List<Map<String, dynamic>> parseAdminCourseCatalog(Object? value) {
  if (value is! Map<String, dynamic> || value['courses'] is! List) {
    throw const FormatException('صيغة فهرس المقررات غير صحيحة.');
  }
  final result = <Map<String, dynamic>>[];
  final identities = <String>{};
  for (final item in value['courses'] as List) {
    if (item is! Map) {
      throw const FormatException('يحتوي فهرس المقررات على سجل غير صالح.');
    }
    final course = Map<String, dynamic>.from(item);
    final id = course['id'];
    if (id is! String || !isSafeAdminContentIdentifier(id)) {
      throw const FormatException('توجد دورة بمعرّف فارغ أو غير صالح في الفهرس.');
    }
    final academyId = course['academyId'];
    if (academyId != null &&
        (academyId is! String || !isSafeAdminContentIdentifier(academyId))) {
      throw const FormatException('يحتوي المقرر على معرّف أكاديمية غير صالح.');
    }
    final identity = '${academyId ?? ''}::$id';
    if (!identities.add(identity)) {
      throw const FormatException('توجد دورة مكررة ضمن الأكاديمية نفسها.');
    }
    result.add(_deepFreezeJson(course) as Map<String, dynamic>);
  }
  return List.unmodifiable(result);
}

Map<String, String> parseAdminAcademyTitles(Object? value) {
  if (value == null) return const {};
  if (value is! List) {
    throw const FormatException('صيغة قائمة الأكاديميات غير صحيحة.');
  }
  final result = <String, String>{};
  for (final item in value) {
    if (item is! Map) {
      throw const FormatException('تحتوي قائمة الأكاديميات على سجل غير صالح.');
    }
    final id = item['id'];
    if (id is! String || !isSafeAdminContentIdentifier(id) || result.containsKey(id)) {
      throw const FormatException('يوجد معرّف أكاديمية فارغ أو مكرر.');
    }
    final title = item['title'];
    var label = id;
    if (title is String && title.trim().isNotEmpty) {
      label = title.trim();
    } else if (title is Map) {
      final ar = title['ar'];
      final en = title['en'];
      if (ar is String && ar.trim().isNotEmpty) {
        label = ar.trim();
      } else if (en is String && en.trim().isNotEmpty) {
        label = en.trim();
      }
    }
    result[id] = label;
  }
  return Map.unmodifiable(result);
}
List<Map<String, dynamic>> parseAdminLevelLessons(Object? value) {
  if (value is! Map<String, dynamic> || value['units'] is! List) {
    throw const FormatException('صيغة مستوى الدورة غير صحيحة.');
  }
  final lessons = <Map<String, dynamic>>[];
  final ids = <String>{};
  for (final unit in value['units'] as List) {
    if (unit is! Map || unit['lessons'] is! List) {
      throw const FormatException('تحتوي الوحدة على بنية دروس غير صحيحة.');
    }
    for (final item in unit['lessons'] as List) {
      if (item is! Map) {
        throw const FormatException('يحتوي المستوى على درس غير صالح.');
      }
      final lesson = Map<String, dynamic>.from(item);
      final id = lesson['id'];
      if (id is! String ||
          !isSafeAdminContentIdentifier(id) ||
          !ids.add(id)) {
        throw const FormatException('يوجد درس بمعرّف فارغ أو مكرر أو غير صالح.');
      }
      lessons.add(_deepFreezeJson({
        ...lesson,
        '_unitTitle': unit['title'],
      }) as Map<String, dynamic>);
    }
  }
  return List.unmodifiable(lessons);
}

Map<String, dynamic> buildAdminLessonRevision(
  Map<String, dynamic> source, {
  required String arabicTitle,
  required String arabicContent,
}) {
  if (arabicTitle.trim().isEmpty || arabicContent.trim().isEmpty) {
    throw const FormatException('عنوان الدرس ومحتواه مطلوبان.');
  }
  final lesson = Map<String, dynamic>.from(
    jsonDecode(jsonEncode(source)) as Map,
  );
  final title = Map<String, dynamic>.from(
    lesson['title'] is Map
        ? lesson['title'] as Map
        : <String, dynamic>{},
  )..['ar'] = arabicTitle.trim();
  final content = Map<String, dynamic>.from(
    lesson['content'] is Map
        ? lesson['content'] as Map
        : <String, dynamic>{},
  );
  final blocks = (content['blocks'] is List
          ? content['blocks'] as List
          : <dynamic>[])
      .map((item) => item is Map
          ? Map<String, dynamic>.from(item)
          : <String, dynamic>{})
      .toList();
  // Match the API's persisted-document policy: revise the first existing
  // Arabic text block, falling back to the first text block only when the
  // lesson has no Arabic text yet. This avoids attaching Arabic to an
  // English-only block when a later Arabic block already exists.
  final textIndex = blocks.indexWhere((block) {
    final text = block['text'];
    final arabic = text is Map ? text['ar'] : null;
    return arabic is String && arabic.trim().isNotEmpty;
  });
  final fallbackTextIndex = textIndex < 0
      ? blocks.indexWhere((block) => block['text'] is Map)
      : textIndex;

  if (fallbackTextIndex < 0) {
    blocks.add({
      'type': 'text',
      'text': {'ar': arabicContent.trim()},
    });
  } else {
    final block = blocks[fallbackTextIndex];
    final text = Map<String, dynamic>.from(block['text'] as Map)
      ..['ar'] = arabicContent.trim();
    block['text'] = text;
  }
  content['blocks'] = blocks;
  lesson['title'] = title;
  lesson['content'] = content;
  lesson['reviewStatus'] = 'needs_review';
  return lesson;
}

String? adminLessonArabicPreview(Map<String, dynamic> lesson) {
  final content = lesson['content'];
  if (content is! Map || content['blocks'] is! List) return null;
  final blocks = (content['blocks'] as List).whereType<Map>();
  for (final block in blocks) {
    final value = block['text'];
    if (value is! Map) continue;
    final arabic = value['ar'];
    if (arabic is String && arabic.trim().isNotEmpty) return arabic.trim();
  }
  for (final block in blocks) {
    final value = block['text'];
    if (value is! Map) continue;
    final english = value['en'];
    if (english is String && english.trim().isNotEmpty) return english.trim();
    if (value.values.any((item) => item is String && item.trim().isNotEmpty)) {
      final first = value.values.firstWhere(
        (item) => item is String && item.trim().isNotEmpty,
      );
      return (first as String).trim();
    }
  }
  return null;
}

String adminCourseReviewStatus(Map<String, dynamic> course) {
  final direct = course['reviewStatus'];
  if (direct is String && direct.trim().isNotEmpty) return direct.trim();
  final provenance = course['provenance'];
  final nested = provenance is Map ? provenance['reviewStatus'] : null;
  if (nested is String && nested.trim().isNotEmpty) return nested.trim();
  return 'needs_review';
}

bool isPendingAdminCourseReview(Map<String, dynamic> course) {
  final status = adminCourseReviewStatus(course);
  return status == 'needs_review' || status == 'in_review';
}

String adminCourseSearchText(
  Map<String, dynamic> course, {
  String? academyTitle,
}) {
  final values = <String>[
    course['id']?.toString() ?? '',
    course['academyId']?.toString() ?? '',
    academyTitle ?? '',
  ];
  for (final field in ['title', 'description']) {
    final value = course[field];
    if (value is String) {
      values.add(value);
    } else if (value is Map) {
      for (final locale in ['ar', 'en']) {
        final localized = value[locale];
        if (localized is String) values.add(localized);
      }
    }
  }
  return values.join(' ').toLowerCase();
}

class AdminCourseReviewPage extends StatefulWidget {
  const AdminCourseReviewPage({super.key, required this.baseUrl});

  final String baseUrl;

  @override
  State<AdminCourseReviewPage> createState() => _AdminCourseReviewPageState();
}

class _AdminCourseReviewPageState extends State<AdminCourseReviewPage> {
  List<Map<String, dynamic>> _courses = const [];
  Map<String, String> _academyTitles = const {};
  bool _loading = false;
  String? _error;
  String _query = '';
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String?>? _refreshInFlight;

  /// Refresh tokens are single-use and rotated by the API. Coalesce concurrent
  /// refresh attempts so parallel 401 responses cannot race the same token.
  Future<String?> _refreshAccessToken() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final pending = _performRefreshAccessToken();
    _refreshInFlight = pending;
    return pending.whenComplete(() {
      if (identical(_refreshInFlight, pending)) {
        _refreshInFlight = null;
      }
    });
  }

  Future<String?> _performRefreshAccessToken() async {
    final refreshToken =
        await _adminCourseReviewStorage.read(key: 'refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) return null;
    try {
      final response = await http.post(
        Uri.parse('${widget.baseUrl}/api/v1/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': refreshToken}),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        await _adminCourseReviewStorage.delete(key: 'access_token');
        await _adminCourseReviewStorage.delete(key: 'refresh_token');
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('استجابة تجديد الجلسة غير صحيحة.');
      }
      final accessToken = decoded['accessToken'];
      final replacement = decoded['refreshToken'];
      if (accessToken is! String ||
          accessToken.isEmpty ||
          replacement is! String ||
          replacement.isEmpty) {
        await _adminCourseReviewStorage.delete(key: 'access_token');
        await _adminCourseReviewStorage.delete(key: 'refresh_token');
        return null;
      }
      await _adminCourseReviewStorage.write(
        key: 'access_token',
        value: accessToken,
      );
      await _adminCourseReviewStorage.write(
        key: 'refresh_token',
        value: replacement,
      );
      return accessToken;
    } catch (_) {
      // A temporary network failure must not erase a still-valid refresh token.
      return null;
    }
  }

  Future<String> _token() async {
    final token = await _adminCourseReviewStorage.read(key: 'access_token');
    if (token != null && token.isNotEmpty) return token;
    final refreshed = await _refreshAccessToken();
    if (refreshed != null) return refreshed;
    throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
  }

  Future<http.Response> _authorizedRequest(
    Future<http.Response> Function(String token) send,
  ) async {
    var token = await _token();
    var response = await send(token).timeout(const Duration(seconds: 25));
    if (response.statusCode == 401) {
      final refreshed = await _refreshAccessToken();
      if (refreshed != null) {
        token = refreshed;
        response = await send(token).timeout(const Duration(seconds: 25));
      }
    }
    return response;
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/catalog/courses'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل فهرس المقررات (HTTP ${response.statusCode}).');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('استجابة فهرس المقررات غير صحيحة.');
      }
      final courses = parseAdminCourseCatalog(decoded);
      final academies = parseAdminAcademyTitles(decoded['academies']);
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _academyTitles = Map.unmodifiable(academies);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _localized(Object? value) {
    if (value is String) return value;
    if (value is Map) {
      final ar = value['ar'];
      final en = value['en'];
      if (ar is String && ar.trim().isNotEmpty) return ar;
      if (en is String && en.trim().isNotEmpty) return en;
    }
    return null;
  }

  String _stateLabel(Object? value) => switch (value?.toString()) {
    'published' => 'منشور',
    'draft' => 'مسودة',
    'review' => 'قيد المراجعة',
    'approved' => 'معتمد',
    'needs_review' => 'بانتظار المراجعة',
    'in_review' => 'قيد التدقيق',
    'rejected' => 'مرفوض',
    'public' => 'عام',
    'private' => 'خاص',
    _ => value?.toString() ?? 'غير محدد',
  };

  List<Map<String, dynamic>> get _visibleCourses {
    final query = _query.trim().toLowerCase();
    return _courses.where((course) {
      final status = course['status']?.toString() ?? 'draft';
      final matchesFilter = switch (_filter) {
        'pending' => isPendingAdminCourseReview(course),
        'published' => status == 'published',
        'draft' => status == 'draft',
        _ => true,
      };
      final searchText = adminCourseSearchText(
        course,
        academyTitle: _academyTitles[course['academyId']?.toString()],
      );
      final matchesQuery = query.isEmpty || searchText.contains(query);
      return matchesFilter && matchesQuery;
    }).toList(growable: false);
  }

  Future<void> _editLesson(
    Map<String, dynamic> course,
    String levelId,
    Map<String, dynamic> levelDocument,
    Map<String, dynamic> lesson,
  ) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    final lessonId = lesson['id']?.toString() ?? '';
    if (![academyId, courseId, levelId, lessonId].every(isSafeAdminContentIdentifier)) return;

    final titleController = TextEditingController(
      text: _localized(lesson['title']) ?? '',
    );
    final bodyController = TextEditingController(
      text: _lessonPreview(lesson) ?? '',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الدرس'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'عنوان الدرس بالعربية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bodyController,
                    minLines: 8,
                    maxLines: 16,
                    decoration: const InputDecoration(
                      labelText: 'المحتوى النصي بالعربية',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'يحافظ الحفظ على بقية بيانات الدرس والوسائط والاختبارات، ويزيد إصدار المستوى. لا يؤدي إلى نشر الدرس.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حفظ التعديلات'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) {
      titleController.dispose();
      bodyController.dispose();
      return;
    }
    if (titleController.text.trim().isEmpty ||
        bodyController.text.trim().isEmpty) {
      titleController.dispose();
      bodyController.dispose();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أدخل عنوان الدرس ومحتواه قبل الحفظ.')),
        );
      }
      return;
    }

    try {
      final replacement = buildAdminLessonRevision(
        lesson,
        arabicTitle: titleController.text,
        arabicContent: bodyController.text,
      );
      final expectedVersion = levelDocument['version'];
      if (expectedVersion is! int || expectedVersion < 1) {
        throw const FormatException(
          'تعذر تحديد إصدار المستوى الحالي؛ أعد تحميل المستوى قبل الحفظ.',
        );
      }
      final requestUri = Uri.parse(
        '${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}/levels/${Uri.encodeComponent(levelId)}/lessons/${Uri.encodeComponent(lessonId)}',
      );
      final requestBody = jsonEncode({
        'document': replacement,
        'expectedVersion': expectedVersion,
      });
      final response = await _authorizedRequest((token) => http.put(
        requestUri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: requestBody,
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر حفظ الدرس (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الدرس وإعادته إلى قائمة المراجعة.')),
      );
      await _showLevelDetails(course, {
        ...levelDocument,
        'version': (levelDocument['version'] is int
                ? levelDocument['version'] as int
                : 1) +
            1,
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    } finally {
      titleController.dispose();
      bodyController.dispose();
    }
  }

  Future<void> _showLevelDetails(
    Map<String, dynamic> course,
    Map levelRef,
  ) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    final levelId = levelRef['id']?.toString() ?? '';
    if (![academyId, courseId, levelId].every(isSafeAdminContentIdentifier)) return;
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}/levels/${Uri.encodeComponent(levelId)}'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map<String, dynamic>) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل المستوى (HTTP ${response.statusCode}).');
      }
      final lessons = parseAdminLevelLessons(decoded);
      if (!mounted) return;
      final pending = lessons.where((lesson) =>
          isPendingAdminCourseReview(lesson)).length;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .82,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(_localized(decoded['title']) ??
                        _localized(levelRef['title']) ?? levelId,
                        style: Theme.of(context).textTheme.titleLarge),
                    Text('الحالة: ${_stateLabel(decoded['status'])} · المراجعة: ${_stateLabel(adminCourseReviewStatus(decoded))} · الإصدار: ${decoded['version'] ?? 1}'),
                    Text('الدروس: ${lessons.length} · بانتظار المراجعة: $pending'),
                    const Divider(height: 28),
                    if (lessons.isEmpty)
                      const Text('لا توجد دروس في هذا المستوى.'),
                    for (final lesson in lessons)
                      Card(
                        child: ExpansionTile(
                          leading: Icon(_reviewIcon(lesson)),
                          title: Text(_localized(lesson['title']) ??
                              lesson['id'].toString()),
                          subtitle: Text(
                            '${_localized(lesson['_unitTitle']) ?? 'وحدة'} · ${_stateLabel(lesson['status'])} · ${_stateLabel(adminCourseReviewStatus(lesson))}',
                          ),
                          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          children: [
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                'المدة التقديرية: ${lesson['estimatedMinutes'] ?? 'غير محددة'} دقيقة',
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(_lessonPreview(lesson) ??
                                'لا يوجد محتوى نصي للمعاينة.'),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  _editLesson(
                                    course,
                                    levelId,
                                    Map<String, dynamic>.from(decoded),
                                    Map<String, dynamic>.from(lesson)
                                      ..remove('_unitTitle'),
                                  );
                                },
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('تحرير الدرس'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'المعاينة لا تغيّر حالة الدرس ولا تنشره. يجب مراجعة النص والوسائط والاختبارات قبل الاعتماد.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    }
  }

  String? _lessonPreview(Map<String, dynamic> lesson) =>
      adminLessonArabicPreview(lesson);

  IconData _reviewIcon(Map<String, dynamic> item) =>
      switch (adminCourseReviewStatus(item)) {
        'approved' => Icons.verified_outlined,
        'rejected' => Icons.block_outlined,
        'in_review' => Icons.rate_review_outlined,
        'needs_review' => Icons.pending_actions_outlined,
        _ => Icons.info_outline,
      };

  Future<void> _showCourseDetails(Map<String, dynamic> course) async {
    final academyId = course['academyId']?.toString() ?? '';
    final courseId = course['id']?.toString() ?? '';
    if (![academyId, courseId].every(isSafeAdminContentIdentifier)) return;
    try {
      final response = await _authorizedRequest((token) => http.get(
        Uri.parse('${widget.baseUrl}/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses/${Uri.encodeComponent(courseId)}'),
        headers: {'Authorization': 'Bearer $token'},
      ));
      final decoded = response.bodyBytes.isEmpty
          ? null
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final detail = decoded is Map
            ? decoded['code'] ?? decoded['title']
            : null;
        throw Exception(detail?.toString() ??
            'تعذر تحميل تفاصيل الدورة (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      final document = Map<String, dynamic>.from(decoded);
      final levels = document['levelRefs'] is List
          ? (document['levelRefs'] as List).whereType<Map>().toList()
          : <Map>[];
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .78,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Text(_localized(document['title']) ?? courseId,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 6),
                    Text('معرّف الدورة: $courseId'),
                    Text('الأكاديمية: ${_academyTitles[academyId] ?? academyId}'),
                    Text('الحالة: ${_stateLabel(document['status'])}'),
                    Text('الظهور: ${_stateLabel(document['visibility'])}'),
                    Text('المراجعة: ${_stateLabel(adminCourseReviewStatus(document))}'),
                    Text('إصدار المحتوى: ${document['contentVersion'] ?? 1}'),
                    const Divider(height: 28),
                    Text('المستويات (${levels.length})',
                        style: Theme.of(context).textTheme.titleMedium),
                    if (levels.isEmpty)
                      const ListTile(
                        leading: Icon(Icons.info_outline),
                        title: Text('لا توجد مستويات مرتبطة بهذه الدورة.'),
                      ),
                    for (final level in levels)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(_localized(level['title']) ??
                            level['id']?.toString() ?? 'مستوى'),
                        subtitle: Text(
                          'الحالة: ${_stateLabel(level['status'])} · المراجعة: ${_stateLabel(adminCourseReviewStatus(Map<String, dynamic>.from(level)))}',
                        ),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () {
                          Navigator.of(context).pop();
                          _showLevelDetails(course, level);
                        },
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'هذه شاشة مراجعة وقراءة فقط. لا يتم اعتماد أو نشر أي محتوى تلقائياً؛ يجب استكمال مراجعة المستويات والدروس قبل إتاحتها للطلاب.',
                      style: TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            error.toString().replaceFirst('Exception: ', ''),
          )),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleCourses;
    final pending = _courses.where(isPendingAdminCourseReview).length;
    final published = _courses.where((course) =>
        course['status']?.toString() == 'published').length;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مراجعة المقررات'),
          actions: [
            IconButton(
              tooltip: 'تحديث الفهرس',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading && _courses.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _courses.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 42),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _SummaryChip(label: 'إجمالي المقررات', value: _courses.length),
                          _SummaryChip(label: 'بانتظار المراجعة', value: pending),
                          _SummaryChip(label: 'منشور', value: published),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        onChanged: (value) => setState(() => _query = value),
                        decoration: const InputDecoration(
                          labelText: 'بحث عن مقرر أو معرّف',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: _filter,
                        decoration: const InputDecoration(
                          labelText: 'تصفية المقررات',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('جميع المقررات')),
                          DropdownMenuItem(value: 'pending', child: Text('بانتظار المراجعة')),
                          DropdownMenuItem(value: 'draft', child: Text('المسودات')),
                          DropdownMenuItem(value: 'published', child: Text('المنشورة')),
                        ],
                        onChanged: (value) =>
                            setState(() => _filter = value ?? 'all'),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        Text(_error!, style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        )),
                      ],
                      const SizedBox(height: 12),
                      Text('النتائج: ${visible.length}',
                          style: Theme.of(context).textTheme.titleMedium),
                      if (visible.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('لا توجد مقررات مطابقة للفلاتر.'),
                        ),
                      for (final course in visible)
                        Card(
                          child: ListTile(
                            leading: const CircleAvatar(
                              child: Icon(Icons.menu_book_outlined),
                            ),
                            title: Text(_localized(course['title']) ??
                                course['id'].toString()),
                            subtitle: Text(
                              '${_academyTitles[course['academyId']?.toString()] ?? course['academyId'] ?? 'أكاديمية غير محددة'}'
                              ' · ${_stateLabel(course['status'])}'
                              ' · ${_stateLabel(adminCourseReviewStatus(course))}',
                            ),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => _showCourseDetails(course),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Chip(
    avatar: const Icon(Icons.assessment_outlined, size: 18),
    label: Text('$label: $value'),
  );
}
