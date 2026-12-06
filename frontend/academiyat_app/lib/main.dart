import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';

const apiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

const certificatePageBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_CERTIFICATE_PAGE_URL',
  defaultValue: '',
);

Uri buildCertificatePageUri({
  required String apiUrl,
  required String certificateNumber,
  String? pageUrl,
}) {
  final normalizedApi = apiUrl.replaceFirst(RegExp(r'/+$'), '');
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? '$normalizedApi/certificate.html'
      : configuredPage;
  return Uri.parse(page).replace(queryParameters: {
    'api': normalizedApi,
    'code': certificateNumber,
  });
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
}

List<String> missingAssessmentQuestionIds(
  Iterable<Map<String, dynamic>> questions,
  Map<String, Set<String>> answers,
) {
  final missing = <String>[];
  for (final question in questions) {
    final id = question['id']?.toString() ?? '';
    if (id.isEmpty) continue;
    final selected = answers[id] ?? const <String>{};
    final type = question['type']?.toString() ?? 'single_choice';
    final answered = type == 'short_answer'
        ? selected.any((value) => value.trim().isNotEmpty)
        : selected.isNotEmpty;
    if (!answered) missing.add(id);
  }
  return missing;
}

double calculateWeightedLearningProgress(
  Iterable<Map<String, dynamic>> enrollments,
) {
  var totalLessons = 0;
  var weightedProgress = 0.0;
  for (final enrollment in enrollments) {
    final tracked = (enrollment['trackedLessons'] as num?)?.toInt() ?? 0;
    if (tracked <= 0) continue;
    final progress = ((enrollment['averageProgressPercent'] as num?)?.toDouble() ?? 0)
        .clamp(0.0, 100.0).toDouble();
    totalLessons += tracked;
    weightedProgress += tracked * progress;
  }
  return totalLessons == 0 ? 0 : weightedProgress / totalLessons;
}

void main() {
  runApp(const AcademiyatApp());
}

class AcademiyatApp extends StatelessWidget {
  const AcademiyatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'أكاديميات | Academiyat',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A7)),
        useMaterial3: true,
      ),
      home: const AcademiyatHomePage(),
    );
  }
}

class Academy {
  const Academy({required this.id, required this.title, required this.stage});

  final String id;
  final Map<String, dynamic> title;
  final String stage;

  factory Academy.fromJson(Map<String, dynamic> json) => Academy(
        id: json['id'] as String,
        title: Map<String, dynamic>.from(json['title'] as Map? ?? const {}),
        stage: json['stage'] as String? ?? 'professional',
      );

  String get arabicTitle => title['ar'] as String? ?? id;
}

class Catalogue {
  const Catalogue({required this.academies, required this.courses});

  final List<Academy> academies;
  final List<Map<String, dynamic>> courses;

  factory Catalogue.fromJson(Map<String, dynamic> json) => Catalogue(
        academies: (json['academies'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Academy.fromJson(Map<String, dynamic>.from(item)))
            .toList(),
        courses: (json['courses'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(),
      );
}

class CatalogueService {
  Future<Catalogue> load() async {
    final response = await http
        .get(Uri.parse('$apiBaseUrl/api/v1/catalog/courses'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الفهرس (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
    }
    return Catalogue.fromJson(decoded);
  }
}

class AcademiyatHomePage extends StatefulWidget {
  const AcademiyatHomePage({super.key});

  @override
  State<AcademiyatHomePage> createState() => _AcademiyatHomePageState();
}

class _AcademiyatHomePageState extends State<AcademiyatHomePage> {
  int _selectedIndex = 0;
  String _searchQuery = '';
  String? _selectedAcademyId;
  late Future<Catalogue> _catalogueFuture;

  static const _sections = <({String title, IconData icon, String subtitle})>[
    (title: 'الرئيسية', icon: Icons.home_outlined, subtitle: 'منصة تعليمية موحدة لجميع المراحل والتخصصات'),
    (title: 'التعليم الأساسي', icon: Icons.school_outlined, subtitle: 'المراحل والصفوف والمناهج الأساسية'),
    (title: 'التعليم الثانوي', icon: Icons.menu_book_outlined, subtitle: 'المسارات العامة والعلمية والأدبية والمهنية'),
    (title: 'التعليم الجامعي', icon: Icons.account_balance_outlined, subtitle: 'الكليات والاختصاصات والبرامج الجامعية'),
    (title: 'الدورات المهنية', icon: Icons.workspace_premium_outlined, subtitle: 'التدريب والمهارات والتطوير المهني'),
  ];

  @override
  void initState() {
    super.initState();
    _catalogueFuture = CatalogueService().load();
  }

  void _reloadCatalogue() {
    setState(() => _catalogueFuture = CatalogueService().load());
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 760;
    final selected = _sections[_selectedIndex];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('أكاديميات'),
          actions: [
            IconButton(
              tooltip: 'تسجيل الدخول والحساب',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const AuthPage(),
              )),
              icon: const Icon(Icons.account_circle_outlined),
            ),
            IconButton(
              tooltip: 'تحديث المحتوى',
              onPressed: _reloadCatalogue,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 8),
          ],
        ),
        drawer: compact
            ? Drawer(
                child: SafeArea(
                  child: _Navigation(
                    selectedIndex: _selectedIndex,
                    onSelected: (index) {
                      setState(() => _selectedIndex = index);
                      Navigator.pop(context);
                    },
                  ),
                ),
              )
            : null,
        body: Row(
          children: [
            if (!compact)
              SizedBox(
                width: 260,
                child: _Navigation(
                  selectedIndex: _selectedIndex,
                  onSelected: (index) => setState(() => _selectedIndex = index),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(selected.title, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(selected.subtitle, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 24),
                  FutureBuilder<Catalogue>(
                    future: _catalogueFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(48),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        return _StatusCard(
                          icon: Icons.cloud_off_outlined,
                          title: 'تعذر الاتصال بالخادم',
                          message: '${snapshot.error}\nعنوان API: $apiBaseUrl',
                          action: FilledButton.icon(
                            onPressed: _reloadCatalogue,
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                        );
                      }

                      final catalogue = snapshot.data!;
                      final selectedStage = switch (_selectedIndex) {
                        1 => 'basic',
                        2 => 'secondary',
                        3 => 'university',
                        4 => 'professional',
                        _ => null,
                      };
                      final visibleCourses = filterCourseCatalogue(
                        catalogue.courses,
                        stage: selectedStage,
                        academyId: _selectedAcademyId,
                        query: _searchQuery,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _StatusCard(
                            icon: Icons.cloud_done_outlined,
                            title: 'تم الاتصال بالخادم',
                            message: 'تم تحميل فهرس الأكاديميات بنجاح. يتم تحميل ملفات كل دورة ومستوى عند فتحها فقط.',
                          ),
                          const SizedBox(height: 20),
                          Text('الأكاديميات', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 12),
                          if (catalogue.academies.isEmpty)
                            const Text('لا توجد أكاديميات منشورة في الفهرس حالياً.')
                          else
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final columns = constraints.maxWidth > 1000
                                    ? 3
                                    : constraints.maxWidth > 600
                                        ? 2
                                        : 1;
                                return GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: catalogue.academies.length,
                                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 2.5,
                                  ),
                                  itemBuilder: (context, index) {
                                    final academy = catalogue.academies[index];
                                    return Card(
                                      child: ListTile(
                                        leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                        title: Text(academy.arabicTitle),
                                        subtitle: Text(academy.id),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          const SizedBox(height: 24),
                          DropdownButtonFormField<String?>(
                            value: _selectedAcademyId,
                            decoration: const InputDecoration(
                              labelText: 'تصفية حسب الأكاديمية',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.school_outlined),
                            ),
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('جميع الأكاديميات'),
                              ),
                              ...catalogue.academies.map((academy) =>
                                DropdownMenuItem<String?>(
                                  value: academy.id,
                                  child: Text(academy.arabicTitle),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _selectedAcademyId = value),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            textInputAction: TextInputAction.search,
                            onChanged: (value) => setState(() => _searchQuery = value),
                            decoration: InputDecoration(
                              labelText: 'ابحث عن دورة أو تخصص',
                              hintText: 'اسم الدورة أو وصفها أو رمزها',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'مسح البحث',
                                      onPressed: () => setState(() => _searchQuery = ''),
                                      icon: const Icon(Icons.clear),
                                    ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text('الدورات المتاحة: ${visibleCourses.length}',
                              style: Theme.of(context).textTheme.titleMedium),
                          if (visibleCourses.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('سيتم عرض الدورات عند إضافتها إلى الفهرس واعتماد نشرها.'),
                            )
                          else
                            ...visibleCourses.map((course) {
                              final academyId = course['academyId'] as String? ?? 'programming';
                              final courseId = course['id'] as String? ?? '';
                              return Card(
                                child: ListTile(
                                  leading: const Icon(Icons.menu_book_outlined),
                                  title: Text(_localizedText(course['title']) ?? courseId),
                                  subtitle: Text('${course['levelCount'] ?? 0} مستويات • ${course['status'] ?? 'draft'}'),
                                  trailing: const Icon(Icons.chevron_left),
                                  onTap: courseId.isEmpty ? null : () {
                                    Navigator.of(context).push(MaterialPageRoute<void>(
                                      builder: (_) => CourseDetailPage(
                                        academyId: academyId,
                                        courseId: courseId,
                                      ),
                                    ));
                                  },
                                ),
                              );
                            }),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 30),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge)),
              ],
            ),
            const SizedBox(height: 10),
            SelectableText(message),
            if (action != null) ...[
              const SizedBox(height: 16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

class _Navigation extends StatelessWidget {
  const _Navigation({required this.selectedIndex, required this.onSelected});

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return ListView(
      children: [
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('الأكاديميات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ),
        for (var i = 0; i < _AcademiyatHomePageState._sections.length; i++)
          ListTile(
            selected: selectedIndex == i,
            leading: Icon(_AcademiyatHomePageState._sections[i].icon),
            title: Text(_AcademiyatHomePageState._sections[i].title),
            onTap: () => onSelected(i),
          ),
      ],
    );
  }
}

String? _localizedText(Object? value) {
  if (value is Map) {
    final map = Map<String, dynamic>.from(value);
    return map['ar'] as String? ?? map['en'] as String?;
  }
  return value?.toString();
}

String _allLocalizedText(Object? value) {
  if (value is Map) {
    return value.values.whereType<String>().join(' ');
  }
  return value?.toString() ?? '';
}

List<Map<String, dynamic>> filterCourseCatalogue(
  Iterable<Map<String, dynamic>> courses, {
  String? stage,
  String? academyId,
  String query = '',
}) {
  final normalizedQuery = query.trim().toLowerCase();
  return courses.where((course) {
    if (stage != null && course['stage'] != stage) return false;
    if (academyId != null && course['academyId'] != academyId) return false;
    if (normalizedQuery.isEmpty) return true;
    final searchable = <String>[
      _allLocalizedText(course['title']),
      _allLocalizedText(course['description']),
      course['id']?.toString() ?? '',
      course['academyId']?.toString() ?? '',
    ].join(' ').toLowerCase();
    return searchable.contains(normalizedQuery);
  }).toList();
}

Future<Map<String, dynamic>> _loadDocument(String path) async {
  final response = await http.get(Uri.parse('$apiBaseUrl$path'))
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw Exception('تعذر تحميل المحتوى (HTTP ${response.statusCode})');
  }
  final decoded = jsonDecode(utf8.decode(response.bodyBytes));
  if (decoded is! Map) throw const FormatException('صيغة المستند غير صحيحة');
  return Map<String, dynamic>.from(decoded);
}

class CourseDetailPage extends StatefulWidget {
  const CourseDetailPage({
    required this.academyId,
    required this.courseId,
    super.key,
  });

  final String academyId;
  final String courseId;

  @override
  State<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends State<CourseDetailPage> {
  late Future<Map<String, dynamic>> _course;
  bool _canViewPrivate = false;
  bool _canEditCourse = false;
  String? _courseEditorMessage;
  late Future<List<Map<String, dynamic>>> _assignedInstructors;
  late Future<List<Map<String, dynamic>>> _instructorLearners;
  bool _isAssignedInstructor = false;
  final _learnerSearchController = TextEditingController();
  final _instructorEmail = TextEditingController();
  String? _enrollmentId;
  bool _enrolling = false;
  String? _enrollmentMessage;

  @override
  void initState() {
    super.initState();
    _course = _loadDocument('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}');
    _assignedInstructors = Future.value(<Map<String, dynamic>>[]);
    _instructorLearners = Future.value(<Map<String, dynamic>>[]);
    _loadEnrollment();
    _checkAdminRole();
  }

  Future<List<Map<String, dynamic>>> _loadInstructorLearners() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/learners'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      final code = decoded is Map ? decoded['code']?.toString() : null;
      throw Exception(code ?? 'تعذر تحميل طلاب الدورة (HTTP ${response.statusCode})');
    }
    return (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _showLearnerAssessmentAttempts(String enrollmentId) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول مجدداً.')),
      );
      return;
    }
    var loadingDialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/learners/$enrollmentId/assessment-attempts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      loadingDialogOpen = false;
      if (response.statusCode != 200) {
        throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] : 'تعذر تحميل نتائج الاختبارات');
      }
      final attempts = decoded is List ? decoded.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList() : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تفاصيل نتائج اختبارات الطالب'),
            content: SizedBox(
              width: 560,
              child: attempts.isEmpty
                  ? const Text('لم يقدّم الطالب أي اختبار بعد.')
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: attempts.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final attempt = attempts[index];
                        return ListTile(
                          leading: Icon(attempt['passed'] == true
                              ? Icons.verified_outlined : Icons.assignment_outlined),
                          title: Text(attempt['assessmentId']?.toString() ?? 'اختبار'),
                          subtitle: Text(
                            'الدرجة: ${attempt['score'] ?? '—'} / ${attempt['maxScore'] ?? '—'}'
                            ' • إصدار ${attempt['assessmentVersion'] ?? '—'}',
                          ),
                          trailing: Text(attempt['passed'] == true ? 'ناجح' : 'لم يجتز'),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        if (loadingDialogOpen) Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _checkAdminRole() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 && mounted) {
        final profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
        final memberships = (profile['memberships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final matchingMemberships = memberships.where((item) =>
            item['academyId'] == widget.academyId
            && item['status'] == 'active'
            && (item['role'] == 'academy_admin' || item['role'] == 'instructor')).toList();
        final membership = matchingMemberships.isEmpty
            ? null
            : matchingMemberships.firstWhere(
                (item) => item['role'] == 'academy_admin',
                orElse: () => matchingMemberships.first,
              );
        final superAdmin = profile['role'] == 'super_admin';
        if (superAdmin || membership != null) {
          final adminResponse = await http.get(
            Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (adminResponse.statusCode == 200 && mounted) {
            setState(() {
              _canViewPrivate = true;
              _canEditCourse = superAdmin || membership?['role'] == 'academy_admin';
              _isAssignedInstructor = !superAdmin && membership?['role'] == 'instructor';
              if (_canEditCourse) _assignedInstructors = _loadAssignedInstructors();
              if (_isAssignedInstructor) _instructorLearners = _loadInstructorLearners();
              _course = Future.value(Map<String, dynamic>.from(jsonDecode(adminResponse.body) as Map));
            });
          }
        }
      }
    } catch (_) {}
  }


  Future<void> _addLevel(Map<String, dynamic> course) async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة مستوى جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف المستوى')),
              TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'اسم المستوى بالعربية')),
              TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'اسم المستوى بالإنجليزية')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إنشاء المستوى')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
      return;
    }
    try {
      final levelId = id.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'expectedCourseVersion': course['contentVersion'],
          'level': {
            'schemaVersion': '1.0.0',
            'documentType': 'level',
            'id': levelId,
            'courseId': widget.courseId,
            'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
            'description': {'ar': '', 'en': ''},
            'units': [
              {
                'id': '${levelId}-unit-01',
                'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
                'order': 1000,
                'lessons': [],
              }
            ],
            'assessments': [],
            'liveSessions': [],
            'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء المستوى');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode == 200 && mounted) {
        setState(() {
          _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
          _courseEditorMessage = 'تم إنشاء المستوى وإضافته إلى الدورة';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      id.dispose(); titleAr.dispose(); titleEn.dispose();
    }
  }

  Future<void> _editCourse(Map<String, dynamic> course) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(course),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الدورة وإعدادات النشر'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل الوصف والمستويات والاختبارات وإعدادات النشر وحالة المراجعة.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الدورة')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final document = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير.');
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': course['contentVersion'], 'document': document}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الدورة');
      }
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(body as Map));
        _courseEditorMessage = 'تم حفظ الدورة وتحديث فهرسها';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _loadEnrollment() async {
    final saved = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (mounted && saved != null) setState(() => _enrollmentId = saved);
  }

  Future<void> _enroll() async {
    if (_enrolling || _enrollmentId != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const AuthPage(),
      ));
      return;
    }
    setState(() {
      _enrolling = true;
      _enrollmentMessage = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر الالتحاق بالدورة');
      }
      final id = (body as Map)['enrollmentId'].toString();
      await _tokenStorage.write(
        key: 'enrollment:${widget.academyId}:${widget.courseId}',
        value: id,
      );
      if (mounted) setState(() {
        _enrollmentId = id;
        _enrollmentMessage = 'أصبحت مسجلاً في هذه الدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _enrollmentMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _enrolling = false);
    }
  }

  @override
  void dispose() {
    _learnerSearchController.dispose();
    _instructorEmail.dispose();
    super.dispose();
  }


  Future<void> _uploadCourseMedia(Map<String, dynamic> course, String kind) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _courseEditorMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _courseEditorMessage = 'جارٍ رفع الملف...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = course['contentVersion'].toString();
      request.files.add(http.MultipartFile(
        'file', stream, file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث الدورة.');
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _courseEditorMessage = kind == 'video' ? 'تم رفع فيديو الدورة' : 'تم رفع PDF الدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }


  Future<void> _unassignInstructor([String? selectedEmail]) async {
    final email = (selectedEmail ?? _instructorEmail.text).trim();
    if (email.isEmpty) {
      setState(() => _courseEditorMessage = 'أدخل بريد المدرب لإلغاء إسناده');
      return;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد إلغاء الإسناد'),
          content: Text('هل تريد إزالة المدرب $email من هذه الدورة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تأكيد الإزالة')),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.delete(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors/${Uri.encodeComponent(email)}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إلغاء إسناد المدرب');
      }
      if (mounted) setState(() {
        _courseEditorMessage = 'تم إلغاء إسناد المدرب من الدورة';
        _assignedInstructors = _loadAssignedInstructors();
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<List<Map<String, dynamic>>> _loadAssignedInstructors() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل قائمة المدربين');
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _assignInstructor() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/instructors'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'email': _instructorEmail.text.trim()}),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إسناد المدرب');
      if (mounted) setState(() {
        _courseEditorMessage = 'تم إسناد المدرب إلى الدورة';
        _assignedInstructors = _loadAssignedInstructors();
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _openCourseMedia(String assetId, String kind) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول للوصول إلى ملفات الدورة')),
      );
      return;
    }
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/media/$assetId/access'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الوسائط');
      }
      final streamUrl = (body as Map)['streamUrl'].toString();
      if (kind == 'image') {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => Dialog(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: InteractiveViewer(
                child: Image.network(
                  streamUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('تعذر تحميل الصورة التعليمية'),
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (kind == 'video') {
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPlayerPage(title: 'فيديو الدورة', streamUrl: streamUrl),
        ));
      } else {
        final opened = await launchUrl(Uri.parse(streamUrl), mode: LaunchMode.externalApplication);
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر فتح ملف PDF')),
          );
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _uploadCourseMedia(Map<String, dynamic> course, String kind) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))
        || (kind == 'image' && !['jpg', 'jpeg', 'png', 'webp'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _courseEditorMessage = 'انتهت جلسة الدخول.');
      return;
    }
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _courseEditorMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _courseEditorMessage = 'جارٍ رفع ملف الدورة...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = course['contentVersion'].toString();
      request.files.add(http.MultipartFile(
        'file', stream, file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث الدورة.');
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _courseEditorMessage = kind == 'video'
            ? 'تم رفع فيديو الدورة وربطه بها'
            : 'تم رفع ملف PDF وربطه بالدورة';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('محتوى الدورة')),
          body: FutureBuilder<Map<String, dynamic>>(
            future: _course,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('تعذر تحميل الدورة: ${snapshot.error}'));
              }
              final course = snapshot.data!;
              final levels = (course['levelRefs'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final courseAssessments = (course['assessments'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final courseMedia = course['media'] is Map
                  ? Map<String, dynamic>.from(course['media'] as Map)
                  : <String, dynamic>{};
              final courseVideos = (courseMedia['videos'] as List? ?? const []).whereType<Map>().toList();
              final coursePdfs = (courseMedia['pdfs'] as List? ?? const []).whereType<Map>().toList();
              final courseImages = (courseMedia['images'] as List? ?? const []).whereType<Map>().toList();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(_localizedText(course['title']) ?? widget.courseId,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(_localizedText(course['description']) ?? ''),
                  if (_isAssignedInstructor) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text('طلاب الدورة ومتابعة تقدمهم',
                              style: Theme.of(context).textTheme.titleLarge),
                        ),
                        IconButton(
                          tooltip: 'تحديث تقدم الطلاب',
                          onPressed: () => setState(() {
                            _instructorLearners = _loadInstructorLearners();
                          }),
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _instructorLearners,
                      builder: (context, learnerSnapshot) {
                        if (learnerSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (learnerSnapshot.hasError) {
                          return _StatusCard(
                            icon: Icons.warning_amber_outlined,
                            title: 'تعذر تحميل قائمة الطلاب',
                            message: learnerSnapshot.error.toString(),
                            action: TextButton.icon(
                              onPressed: () => setState(() {
                                _instructorLearners = _loadInstructorLearners();
                              }),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          );
                        }
                        final learners = learnerSnapshot.data ?? const <Map<String, dynamic>>[];
                        final search = _learnerSearchController.text.trim().toLowerCase();
                        final visibleLearners = search.isEmpty
                            ? learners
                            : learners.where((learner) =>
                                (learner['email']?.toString().toLowerCase() ?? '').contains(search)).toList();
                        if (learners.isEmpty) {
                          return const _StatusCard(
                            icon: Icons.people_outline,
                            title: 'لا يوجد طلاب مسجلون بعد',
                            message: 'ستظهر هنا حسابات الطلاب الذين التحقوا بهذه الدورة مع تقدمهم التعليمي.',
                          );
                        }
                        final completed = learners.where((item) =>
                            item['enrollmentStatus'] == 'completed').length;
                        final certificates = learners.where((item) =>
                            item['hasIssuedCertificate'] == true).length;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _learnerSearchController,
                              decoration: InputDecoration(
                                labelText: 'البحث عن طالب بالبريد الإلكتروني',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _learnerSearchController.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'مسح البحث',
                                        onPressed: () {
                                          _learnerSearchController.clear();
                                          setState(() {});
                                        },
                                        icon: const Icon(Icons.close),
                                      ),
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                Chip(label: Text('الطلاب: ${learners.length}')),
                                Chip(label: Text('مكتملة: $completed')),
                                Chip(label: Text('شهادات صادرة: $certificates')),
                              ],
                            ),
                            if (visibleLearners.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text('لا توجد نتائج مطابقة للبحث.'),
                              ),
                            for (final learner in visibleLearners)
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(Icons.person_outline),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(learner['email']?.toString() ?? 'طالب',
                                                style: Theme.of(context).textTheme.titleSmall),
                                          ),
                                          if (learner['hasIssuedCertificate'] == true)
                                            const Tooltip(
                                              message: 'صدرت شهادة إتمام',
                                              child: Icon(Icons.workspace_premium_outlined),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(
                                        value: ((learner['averageProgressPercent'] as num?)?.toDouble() ?? 0)
                                            .clamp(0, 100) / 100,
                                      ),
                                      const SizedBox(height: 6),
                                      Text('التقدم: ${learner['averageProgressPercent'] ?? 0}%'
                                          ' • الدروس المكتملة: ${learner['completedLessons'] ?? 0}'
                                          ' من ${learner['trackedLessons'] ?? 0}'),
                                      Text('محاولات الاختبارات: ${learner['assessmentAttempts'] ?? 0}'
                                          ' • متوسط الدرجات: ${learner['averageAssessmentScore'] ?? '—'}'),
                                      Text('آخر نشاط: ${learner['lastActivityAt'] ?? 'لم يبدأ بعد'}'),
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton.icon(
                                          onPressed: learner['enrollmentId'] == null
                                              ? null
                                              : () => _showLearnerAssessmentAttempts(learner['enrollmentId'].toString()),
                                          icon: const Icon(Icons.quiz_outlined),
                                          label: const Text('عرض تفاصيل محاولات الاختبارات'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (_canEditCourse) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _editCourse(course),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('تحرير الدورة والمناهج والاختبارات'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => _addLevel(course),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة مستوى'),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: () => _uploadCourseMedia(course, 'video'),
                          icon: const Icon(Icons.video_call_outlined),
                          label: const Text('رفع فيديو للدورة'),
                        ),
                        TextButton.icon(
                          onPressed: () => _uploadCourseMedia(course, 'pdf'),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('رفع PDF للدورة'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _instructorEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'بريد المدرب الموجود في الأكاديمية',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _assignInstructor,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('إسناد المدرب لهذه الدورة'),
                    ),
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      onPressed: _unassignInstructor,
                      icon: const Icon(Icons.person_remove_alt_1),
                      label: const Text('إلغاء إسناد المدرب من الدورة'),
                    ),
                    const SizedBox(height: 12),
                    Text('المدربون المكلّفون بالدورة', style: Theme.of(context).textTheme.titleMedium),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _assignedInstructors,
                      builder: (context, instructorSnapshot) {
                        if (instructorSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(8),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (instructorSnapshot.hasError) {
                          return Text(instructorSnapshot.error.toString());
                        }
                        final instructors = instructorSnapshot.data ?? const <Map<String, dynamic>>[];
                        if (instructors.isEmpty) return const Text('لم يتم إسناد مدربين لهذه الدورة بعد.');
                        return Column(
                          children: [
                            for (final instructor in instructors)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.person_outline),
                                title: Text(instructor['email'].toString()),
                                subtitle: Text('تاريخ الإسناد: ${instructor['assignedAt']}'),
                                trailing: IconButton(
                                  tooltip: 'إلغاء إسناد هذا المدرب',
                                  icon: const Icon(Icons.person_remove_alt_1),
                                  onPressed: () => _unassignInstructor(instructor['email'].toString()),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (_courseEditorMessage != null) Text(_courseEditorMessage!),
                  ],
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty || courseImages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('ملفات الدورة', style: Theme.of(context).textTheme.titleLarge),
                    if (_canViewPrivate) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'video'),
                            icon: const Icon(Icons.video_library_outlined),
                            label: const Text('رفع فيديو للدورة'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'pdf'),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('رفع PDF للدورة'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _uploadCourseMedia(course, 'image'),
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('رفع صورة للدورة'),
                          ),
                        ],
                      ),
                      if (_courseEditorMessage != null) Text(_courseEditorMessage!),
                    ],
                    for (final video in courseVideos)
                      ListTile(
                        leading: const Icon(Icons.play_circle_outline),
                        title: const Text('فيديو الدورة'),
                        onTap: () => _openCourseMedia(video['assetId'].toString(), 'video'),
                      ),
                    for (final pdf in coursePdfs)
                      ListTile(
                        leading: const Icon(Icons.picture_as_pdf_outlined),
                        title: const Text('ملف PDF للدورة'),
                        onTap: () => _openCourseMedia(pdf['assetId'].toString(), 'pdf'),
                      ),
                    for (final image in courseImages)
                      _PrivateLessonImage(
                        assetId: image['assetId'].toString(),
                        title: 'صورة الدورة',
                      ),
                  ],
                  const SizedBox(height: 16),
                  if (!_canViewPrivate)
                    FilledButton.icon(
                      onPressed: _enrolling || _enrollmentId != null ? null : _enroll,
                      icon: _enrolling
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.school_outlined),
                      label: Text(_enrollmentId == null ? 'التحاق بالدورة' : 'أنت مسجل في الدورة'),
                    ),
                  if (_enrollmentMessage != null && !_canViewPrivate) ...[
                    const SizedBox(height: 8),
                    Text(_enrollmentMessage!),
                  ],
                  if (courseAssessments.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text('اختبارات الدورة', style: Theme.of(context).textTheme.titleLarge),
                    for (final assessment in courseAssessments)
                      ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localizedText(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('${(assessment['questions'] as List? ?? const []).length} أسئلة • الإصدار ${assessment['version'] ?? 1}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AssessmentPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: null,
                            assessment: assessment,
                          ),
                        )),
                      ),
                  ],
                  const SizedBox(height: 20),
                  Text('المستويات', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  for (final level in levels)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(_localizedText(level['title']) ?? level['id'].toString()),
                        subtitle: Text('المستوى • ${level['status'] ?? 'draft'}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => LevelDetailPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: level['id'].toString(),
                            enrollmentId: _enrollmentId,
                          ),
                        )),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
}

class LevelDetailPage extends StatefulWidget {
  const LevelDetailPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.enrollmentId,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final String? enrollmentId;

  @override
  State<LevelDetailPage> createState() => _LevelDetailPageState();
}

class _LevelDetailPageState extends State<LevelDetailPage> {
  late Future<Map<String, dynamic>> _level;
  late Future<List<Map<String, dynamic>>> _liveSessions;
  bool _canEditContent = false;
  String? _authoringMessage;

  Future<void> _checkAdminRole() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200 && mounted) {
        final profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
        final memberships = (profile['memberships'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final matchingMemberships = memberships.where((item) =>
            item['academyId'] == widget.academyId
            && item['status'] == 'active'
            && (item['role'] == 'academy_admin' || item['role'] == 'instructor')).toList();
        final membership = matchingMemberships.isEmpty ? null : matchingMemberships.first;
        if (profile['role'] == 'super_admin' || membership != null) {
          final adminResponse = await http.get(
            Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 12));
          if (adminResponse.statusCode == 200 && mounted) {
            setState(() {
              _canEditContent = true;
              _level = Future.value(Map<String, dynamic>.from(jsonDecode(adminResponse.body) as Map));
            });
          }
        }
      }
    } catch (_) {}
  }



  Future<List<Map<String, dynamic>>> _loadLiveSessions() async {
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null) return [];
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/live-sessions'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 403 || response.statusCode == 404) return [];
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الجلسات المباشرة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('قائمة الجلسات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _joinMeet(String meetingUrl) async {
    final uri = Uri.tryParse(meetingUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.toLowerCase() != 'meet.google.com') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط Google Meet غير صالح')),
      );
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح Google Meet')),
      );
    }
  }

  List<Widget> _liveSessionTiles(List<Map<String, dynamic>> sessions) => [
        for (final session in sessions)
          Card(
            child: ListTile(
              leading: const Icon(Icons.video_call_outlined),
              title: Text(_localizedText(session['title']) ?? 'جلسة مباشرة'),
              subtitle: Text(session['startsAt']?.toString() ?? ''),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => _joinMeet(session['meetingUrl']?.toString() ?? ''),
            ),
          ),
      ];

  Future<void> _addLiveSession(Map<String, dynamic> level) async {
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final meetingUrl = TextEditingController();
    final startsAt = TextEditingController(
      text: DateTime.now().add(const Duration(hours: 1)).toUtc().toIso8601String(),
    );
    final endsAt = TextEditingController(
      text: DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String(),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('جدولة جلسة Google Meet'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الجلسة بالعربية')),
                  TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الجلسة بالإنجليزية')),
                  TextField(controller: meetingUrl, decoration: const InputDecoration(labelText: 'رابط Google Meet')),
                  TextField(controller: startsAt, decoration: const InputDecoration(labelText: 'بداية الجلسة (ISO 8601 / UTC)')),
                  TextField(controller: endsAt, decoration: const InputDecoration(labelText: 'نهاية الجلسة (ISO 8601 / UTC)')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الجلسة')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _authoringMessage = 'انتهت جلسة الدخول.');
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
    try {
      final sessionId = 'meet-${DateTime.now().millisecondsSinceEpoch}';
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/live-sessions'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'expectedVersion': level['version'],
          'session': {
            'id': sessionId,
            'provider': 'google_meet',
            'title': {'ar': titleAr.text.trim(), 'en': titleEn.text.trim()},
            'meetingUrl': meetingUrl.text.trim(),
            'startsAt': startsAt.text.trim(),
            'endsAt': endsAt.text.trim(),
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر جدولة الجلسة');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم حفظ الجلسة لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _liveSessions = _loadLiveSessions();
        _authoringMessage = 'تمت إضافة جلسة Google Meet';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
    }
  }

  Future<void> _openMedia(String assetId, String kind, String title, {String? lessonId}) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول لعرض المحتوى')),
      );
      return;
    }
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/media/$assetId/access'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الوسائط');
      }
      final streamUrl = (body as Map)['streamUrl'].toString();
      if (kind == 'video') {
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPlayerPage(
            title: title,
            streamUrl: streamUrl,
            academyId: widget.academyId,
            courseId: widget.courseId,
            levelId: widget.levelId,
            lessonId: lessonId,
            enrollmentId: widget.enrollmentId,
            accessToken: token,
          ),
        ));
      } else {
        final opened = await launchUrl(
          Uri.parse(streamUrl),
          mode: LaunchMode.externalApplication,
        );
        if (!opened && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر فتح ملف PDF')),
          );
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  List<Widget> _mediaActions(Object? rawMedia, {String? lessonId}) {
    if (rawMedia is! Map) return const [];
    final media = Map<String, dynamic>.from(rawMedia);
    final videos = (media['videos'] as List? ?? const []).whereType<Map>();
    final pdfs = (media['pdfs'] as List? ?? const []).whereType<Map>();
    final images = (media['images'] as List? ?? const []).whereType<Map>();
    return [
      for (final image in images)
        _PrivateLessonImage(
          assetId: image['assetId'].toString(),
          title: 'صورة تعليمية',
        ),
      for (final video in videos)
        ListTile(
          leading: const Icon(Icons.play_circle_outline),
          title: const Text('فيديو تعليمي'),
          onTap: () => _openMedia(video['assetId'].toString(), 'video', 'فيديو تعليمي', lessonId: lessonId),
        ),
      for (final pdf in pdfs)
        ListTile(
          leading: const Icon(Icons.picture_as_pdf_outlined),
          title: const Text('ملف PDF تعليمي'),
          onTap: () => _openMedia(pdf['assetId'].toString(), 'pdf', 'ملف تعليمي'),
        ),
    ];
  }


  Future<void> _uploadMedia(
    Map<String, dynamic> level,
    String kind, {
    String? unitId,
    String? lessonId,
  }) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kind == 'video'
          ? ['mp4', 'webm']
          : kind == 'image'
              ? ['jpg', 'jpeg', 'png', 'webp']
              : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : extension == 'jpg' || extension == 'jpeg'
                    ? 'image/jpeg'
                    : extension == 'png'
                        ? 'image/png'
                        : extension == 'webp'
                            ? 'image/webp'
                            : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      setState(() => _authoringMessage = 'انتهت جلسة الدخول.');
      return;
    }
    final stream = file.readStream ??
        (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
    if (stream == null) {
      setState(() => _authoringMessage = 'تعذر قراءة الملف من الجهاز.');
      return;
    }
    setState(() => _authoringMessage = 'جارٍ رفع الملف...');
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/media'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.fields['kind'] = kind;
      request.fields['expectedVersion'] = level['version'].toString();
      if (unitId != null) request.fields['unitId'] = unitId;
      if (lessonId != null) request.fields['lessonId'] = lessonId;
      request.files.add(http.MultipartFile(
        'file',
        stream,
        file.size,
        filename: file.name,
        contentType: MediaType.parse(contentType),
      ));
      final sent = await request.send().timeout(const Duration(minutes: 20));
      final response = await http.Response.fromStream(sent);
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = switch (kind) {
          'video' => 'تم رفع الفيديو وربطه بالمحتوى',
          'image' => 'تم رفع الصورة وربطها بالمحتوى',
          _ => 'تم رفع PDF وربطه بالمحتوى',
        };
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Widget _buildLessonContentBlock(Map block) {
    final type = block['type']?.toString() ?? 'text';
    final text = _localizedText(block['text']) ?? '';
    switch (type) {
      case 'heading':
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        );
      case 'code':
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            block['code']?.toString() ?? '',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        );
      case 'quote':
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsetsDirectional.only(start: 14, top: 8, bottom: 8),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(width: 3, color: Theme.of(context).colorScheme.primary),
            ),
          ),
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
        );
      case 'callout':
        return Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(text.isEmpty ? (block['code']?.toString() ?? '') : text),
          ),
        );
      case 'image':
        {
          final assetId = block['assetId']?.toString() ?? '';
          if (assetId.isEmpty) {
            return ListTile(
              leading: const Icon(Icons.image_not_supported_outlined),
              title: Text(text.isEmpty ? 'صورة تعليمية' : text),
              subtitle: const Text('لم يتم ربط ملف الصورة بعد'),
            );
          }
          return _PrivateLessonImage(
            assetId: assetId,
            title: text.isEmpty ? 'صورة تعليمية' : text,
          );
        }
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectableText(text.isNotEmpty ? text : block['code']?.toString() ?? ''),
        );
    }
  }

  Future<void> _editLevel(Map<String, dynamic> level) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(level),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير المستوى والوحدات'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل الوحدات وترتيبها والدروس والاختبارات والوسائط والجلسات.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ المستوى')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final replacement = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول.');
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ المستوى');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم حفظ المستوى وإصدار نسخة جديدة';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editLessonStructured(
    Map<String, dynamic> level, Map<String, dynamic> lesson,
  ) async {
    final title = lesson['title'] is Map
        ? Map<String, dynamic>.from(lesson['title'] as Map) : <String, dynamic>{};
    final blocks = ((lesson['content'] as Map?)?['blocks'] as List? ?? const [])
        .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    final textIndex = blocks.indexWhere((item) => item['type'] == 'text');
    final codeIndex = blocks.indexWhere((item) => item['type'] == 'code');
    final textBlock = textIndex >= 0 ? blocks[textIndex] : <String, dynamic>{};
    final localized = textBlock['text'] is Map
        ? Map<String, dynamic>.from(textBlock['text'] as Map) : <String, dynamic>{};
    final titleAr = TextEditingController(text: title['ar']?.toString() ?? '');
    final titleEn = TextEditingController(text: title['en']?.toString() ?? '');
    final bodyAr = TextEditingController(text: localized['ar']?.toString() ?? '');
    final bodyEn = TextEditingController(text: localized['en']?.toString() ?? '');
    final code = TextEditingController(text: codeIndex >= 0 ? blocks[codeIndex]['code']?.toString() ?? '' : '');
    final language = TextEditingController(text: codeIndex >= 0 ? blocks[codeIndex]['language']?.toString() ?? 'text' : 'text');
    final headingAr = TextEditingController();
    final headingEn = TextEditingController();
    final quoteAr = TextEditingController();
    final calloutAr = TextEditingController();
    final minutes = TextEditingController(text: (lesson['estimatedMinutes'] ?? 15).toString());
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('محرر الدرس'),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                  TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                  TextField(
                    controller: minutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'المدة التقديرية بالدقائق'),
                  ),
                  const Divider(height: 28),
                  TextField(
                    controller: bodyAr, minLines: 5, maxLines: 12,
                    decoration: const InputDecoration(labelText: 'شرح الدرس بالعربية', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: bodyEn, minLines: 4, maxLines: 10,
                    decoration: const InputDecoration(labelText: 'شرح الدرس بالإنجليزية', border: OutlineInputBorder()),
                  ),
                  const Divider(height: 28),
                  TextField(controller: language, decoration: const InputDecoration(labelText: 'لغة المثال البرمجي (مثل dart أو python أو sql)')),
                  TextField(
                    controller: code, minLines: 3, maxLines: 10,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(labelText: 'مثال برمجي / نص توضيحي', border: OutlineInputBorder()),
                  ),
                  const Divider(height: 28),
                  Text('إضافة عناصر تعليمية جديدة', style: Theme.of(context).textTheme.titleMedium),
                  TextField(controller: headingAr, decoration: const InputDecoration(labelText: 'عنوان فرعي جديد بالعربية (اختياري)')),
                  TextField(controller: headingEn, decoration: const InputDecoration(labelText: 'عنوان فرعي جديد بالإنجليزية (اختياري)')),
                  TextField(controller: quoteAr, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'اقتباس أو ملاحظة (اختياري)')),
                  TextField(controller: calloutAr, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'مربع تنبيه / معلومة مهمة (اختياري)')),
                  const SizedBox(height: 8),
                  const Text('يحافظ المحرر على بقية كتل المحتوى والوسائط والاختبارات المرتبطة بالدرس.'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ التعديلات')),
          ],
        ),
      ),
    );
    if (accepted == true) {
      final parsedMinutes = int.tryParse(minutes.text.trim());
      if (titleAr.text.trim().isEmpty || parsedMinutes == null || parsedMinutes < 0 || parsedMinutes > 1440) {
        if (mounted) setState(() => _authoringMessage = 'أدخل عنواناً عربياً ومدة صحيحة بين 0 و1440 دقيقة.');
      } else {
        final updated = Map<String, dynamic>.from(lesson);
        updated['title'] = {
          'ar': titleAr.text.trim(),
          if (titleEn.text.trim().isNotEmpty) 'en': titleEn.text.trim(),
        };
        updated['estimatedMinutes'] = parsedMinutes;
        final nextBlocks = List<Map<String, dynamic>>.from(blocks);
        if (bodyAr.text.trim().isNotEmpty || bodyEn.text.trim().isNotEmpty) {
          final nextText = <String, dynamic>{
            'type': 'text',
            'text': {
              if (bodyAr.text.trim().isNotEmpty) 'ar': bodyAr.text.trim(),
              if (bodyEn.text.trim().isNotEmpty) 'en': bodyEn.text.trim(),
            },
          };
          if (textIndex >= 0) {
            nextBlocks[textIndex] = {...nextBlocks[textIndex], ...nextText};
          } else {
            nextBlocks.insert(0, nextText);
          }
        } else if (textIndex >= 0) {
          nextBlocks.removeAt(textIndex);
        }
        final refreshedCodeIndex = nextBlocks.indexWhere((item) => item['type'] == 'code');
        if (code.text.trim().isNotEmpty) {
          final nextCode = {
            'type': 'code',
            'language': language.text.trim().isEmpty ? 'text' : language.text.trim(),
            'code': code.text,
          };
          if (refreshedCodeIndex >= 0) {
            nextBlocks[refreshedCodeIndex] = {...nextBlocks[refreshedCodeIndex], ...nextCode};
          } else {
            nextBlocks.add(nextCode);
          }
        } else if (refreshedCodeIndex >= 0) {
          nextBlocks.removeAt(refreshedCodeIndex);
        }
        if (headingAr.text.trim().isNotEmpty || headingEn.text.trim().isNotEmpty) {
          nextBlocks.add({
            'type': 'heading',
            'text': {
              if (headingAr.text.trim().isNotEmpty) 'ar': headingAr.text.trim(),
              if (headingEn.text.trim().isNotEmpty) 'en': headingEn.text.trim(),
            },
          });
        }
        if (quoteAr.text.trim().isNotEmpty) {
          nextBlocks.add({'type': 'quote', 'text': {'ar': quoteAr.text.trim()}});
        }
        if (calloutAr.text.trim().isNotEmpty) {
          nextBlocks.add({'type': 'callout', 'text': {'ar': calloutAr.text.trim()}});
        }
        final content = lesson['content'] is Map
            ? Map<String, dynamic>.from(lesson['content'] as Map) : <String, dynamic>{};
        content['blocks'] = nextBlocks;
        updated['content'] = content;
        await _saveLessonDocument(level, updated);
      }
    }
    for (final controller in [titleAr, titleEn, bodyAr, bodyEn, code, language, minutes, headingAr, headingEn, quoteAr, calloutAr]) {
      controller.dispose();
    }
  }

  Future<void> _editLesson(Map<String, dynamic> level, Map<String, dynamic> lesson) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(lesson),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير محتوى الدرس بالكامل'),
          content: SizedBox(
            width: 680,
            child: TextField(
              controller: controller,
              minLines: 14,
              maxLines: 28,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يمكن تعديل العنوان والمحتوى والكتل البرمجية والوسائط والملفات والمراجع.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الدرس')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final updated = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      await _saveLessonDocument(level, updated);
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = 'صيغة JSON غير صحيحة: $error');
    } finally {
      controller.dispose();
    }
  }

  Future<void> _saveLessonDocument(Map<String, dynamic> level, Map<String, dynamic> lesson) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final lessonId = lesson['id'].toString();
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/lessons/$lessonId'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': lesson}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الدرس');
      }
      if (mounted) {
        setState(() {
          _level = Future.value(Map<String, dynamic>.from(body as Map));
          _authoringMessage = 'تم حفظ الدرس وإصدار المستوى الجديد';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addLesson(Map<String, dynamic> level) async {
    final units = (level['units'] as List? ?? const []).whereType<Map>().toList();
    if (units.isEmpty) {
      setState(() => _authoringMessage = 'أضف وحدة إلى المستوى أولاً.');
      return;
    }
    final unit = Map<String, dynamic>.from(units.first);
    final unitId = unit['id'].toString();
    final existing = (unit['lessons'] as List? ?? const []).whereType<Map>().toList();
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final contentAr = TextEditingController();
    String placement = 'end';
    String? anchor = existing.isEmpty ? null : existing.first['id'].toString();
    final request = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إضافة درس إلى المستوى'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الدرس')),
                    TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                    TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                    TextField(controller: contentAr, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'محتوى الدرس')),
                    DropdownButtonFormField<String>(
                      value: placement,
                      decoration: const InputDecoration(labelText: 'موضع الدرس'),
                      items: existing.isEmpty
                          ? const [DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة'))]
                          : const [
                              DropdownMenuItem(value: 'before', child: Text('قبل درس')),
                              DropdownMenuItem(value: 'after', child: Text('بعد درس')),
                              DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة')),
                            ],
                      onChanged: (value) => refreshDialog(() => placement = value ?? 'end'),
                    ),
                    if (placement != 'end' && existing.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: anchor,
                        decoration: const InputDecoration(labelText: 'الدرس المرجعي'),
                        items: existing.map((item) => DropdownMenuItem(
                          value: item['id'].toString(),
                          child: Text(_localizedText(item['title']) ?? item['id'].toString()),
                        )).toList(),
                        onChanged: (value) => refreshDialog(() => anchor = value),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, {
                  'id': id.text.trim(),
                  'titleAr': titleAr.text.trim(),
                  'titleEn': titleEn.text.trim(),
                  'contentAr': contentAr.text,
                  'placement': placement,
                  'anchor': anchor,
                }),
                child: const Text('إضافة'),
              ),
            ],
          ),
        ),
      ),
    );
    if (request == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    if ((request['id'] as String).isEmpty || (request['titleAr'] as String).isEmpty) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      setState(() => _authoringMessage = 'أدخل معرّف الدرس وعنوانه العربي.');
      return;
    }
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/lessons'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'unitId': unitId,
          'placement': request['placement'],
          'anchorLessonId': request['anchor'],
          'expectedVersion': level['version'],
          'lesson': {
            'id': request['id'],
            'title': {'ar': request['titleAr'], 'en': request['titleEn']},
            'order': 1000,
            'status': 'draft',
            'estimatedMinutes': 15,
            'content': {'blocks': [
              {'type': 'text', 'text': {'ar': request['contentAr'], 'en': ''}}
            ]},
            'media': {'videos': [], 'pdfs': []},
            'assessmentRefs': [],
            'prerequisites': [],
            'contentVersion': 1,
          },
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر إضافة الدرس');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تمت إضافة الدرس في الموضع المحدد';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
    }
  }


  Future<void> _editAssessment(Map<String, dynamic> level, Map<String, dynamic> assessment) async {
    final controller = TextEditingController(
      text: const JsonEncoder.withIndent('  ').convert(assessment),
    );
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحرير الاختبار والأسئلة'),
          content: SizedBox(
            width: 640,
            child: TextField(
              controller: controller,
              minLines: 12,
              maxLines: 24,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'حرّر JSON الاختبار، الأسئلة، الخيارات، الإجابات الصحيحة والتصحيح.',
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ الاختبار')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      controller.dispose();
      return;
    }
    try {
      final replacement = Map<String, dynamic>.from(jsonDecode(controller.text) as Map);
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة المدير.');
      final assessmentId = assessment['id'].toString();
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments/$assessmentId'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر حفظ الاختبار');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم حفظ الاختبار وتحديث إصداره';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      controller.dispose();
    }
  }

  Future<void> _addAssessment(Map<String, dynamic> level) async {
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final questionId = TextEditingController(text: 'question-1');
    final promptAr = TextEditingController();
    final promptEn = TextEditingController();
    final answer = TextEditingController();
    final optionA = TextEditingController();
    final optionB = TextEditingController();
    String type = 'single_choice';
    final request = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إنشاء اختبار جديد'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الاختبار')),
                    TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الاختبار بالعربية')),
                    TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الاختبار بالإنجليزية')),
                    const Divider(height: 28),
                    DropdownButtonFormField<String>(
                      value: type,
                      decoration: const InputDecoration(labelText: 'نوع السؤال الأول'),
                      items: const [
                        DropdownMenuItem(value: 'single_choice', child: Text('اختيار من متعدد (إجابة واحدة)')),
                        DropdownMenuItem(value: 'multiple_choice', child: Text('اختيار متعدد (عدة إجابات صحيحة)')),
                        DropdownMenuItem(value: 'short_answer', child: Text('إجابة قصيرة')),
                      ],
                      onChanged: (value) => refresh(() => type = value ?? 'single_choice'),
                    ),
                    TextField(controller: questionId, decoration: const InputDecoration(labelText: 'معرّف السؤال')),
                    TextField(controller: promptAr, decoration: const InputDecoration(labelText: 'نص السؤال بالعربية')),
                    TextField(controller: promptEn, decoration: const InputDecoration(labelText: 'نص السؤال بالإنجليزية')),
                    if (type == 'single_choice') ...[
                      TextField(controller: optionA, decoration: const InputDecoration(labelText: 'الخيار الأول')),
                      TextField(controller: optionB, decoration: const InputDecoration(labelText: 'الخيار الثاني')),
                      TextField(
                        controller: answer,
                        decoration: InputDecoration(
                          labelText: type == 'multiple_choice'
                              ? 'معرّفات الإجابات الصحيحة مفصولة بفواصل'
                              : 'معرّف الإجابة الصحيحة (option-1 أو option-2)',
                        ),
                      ),
                    ] else
                      TextField(
                        controller: answer,
                        decoration: const InputDecoration(labelText: 'الإجابة النصية الصحيحة'),
                        helperText: 'تُحفظ الإجابة الصحيحة في الخادم ولا تُعرض للطالب.',
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إنشاء الاختبار')),
            ],
          ),
        ),
      ),
    );
    if (request != true) {
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
      return;
    }
    final valid = id.text.trim().isNotEmpty && titleAr.text.trim().isNotEmpty
        && questionId.text.trim().isNotEmpty && promptAr.text.trim().isNotEmpty
        && answer.text.trim().isNotEmpty
        && (type == 'short_answer' || (optionA.text.trim().isNotEmpty && optionB.text.trim().isNotEmpty
            && answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().isNotEmpty
            && answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).every((value) => ['option-1', 'option-2'].contains(value))
            && (type != 'single_choice' || answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).length == 1)));
    if (!valid) {
      setState(() => _authoringMessage = 'أكمل الحقول المطلوبة وتأكد من معرّف الإجابة الصحيحة.');
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
      return;
    }
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول.');
      final replacement = Map<String, dynamic>.from(level);
      final assessments = (replacement['assessments'] as List? ?? const [])
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
      if (assessments.any((item) => item['id'] == id.text.trim())) {
        throw Exception('معرّف الاختبار مستخدم مسبقاً.');
      }
      final question = <String, dynamic>{
        'id': questionId.text.trim(),
        'type': type,
        'points': 1,
        'prompt': {'ar': promptAr.text.trim(), if (promptEn.text.trim().isNotEmpty) 'en': promptEn.text.trim()},
        if (type == 'short_answer')
          'correctTextAnswers': [answer.text.trim()]
        else ...{
          'options': [
            {'id': 'option-1', 'text': {'ar': optionA.text.trim()}},
            {'id': 'option-2', 'text': {'ar': optionB.text.trim()}},
          ],
          'correctOptionIds': answer.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toSet().toList(),
        },
      };
      assessments.add({
        'id': id.text.trim(),
        'title': {'ar': titleAr.text.trim(), if (titleEn.text.trim().isNotEmpty) 'en': titleEn.text.trim()},
        'scope': 'level',
        'questions': [question],
        'status': 'draft',
        'version': 1,
      });
      replacement['assessments'] = assessments;
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': level['version'], 'document': replacement}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر إنشاء الاختبار');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم إنشاء الاختبار كمسودة. سيخضع للمراجعة قبل نشره للطلاب.';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      for (final controller in [id, titleAr, titleEn, questionId, promptAr, promptEn, answer, optionA, optionB]) {
        controller.dispose();
      }
    }
  }

  Future<void> _markLessonCompleted(String lessonId) async {
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول والتحق بالدورة أولاً')),
      );
      return;
    }
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/progress'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': widget.levelId,
          'lessonId': lessonId,
          'state': 'completed',
          'progressPercent': 100,
          'lastPositionSeconds': 0,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر حفظ التقدم');
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل إكمال الدرس')),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _level = _loadDocument(
      '/api/v1/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}',
    );
    _liveSessions = _loadLiveSessions();
    _checkAdminRole();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('دروس المستوى')),
          body: FutureBuilder<Map<String, dynamic>>(
            future: _level,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('تعذر تحميل المستوى: ${snapshot.error}'));
              }
              final level = snapshot.data!;
              final units = (level['units'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              final assessments = (level['assessments'] as List? ?? const [])
                  .whereType<Map>()
                  .map((item) => Map<String, dynamic>.from(item))
                  .toList();
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(_localizedText(level['title']) ?? widget.levelId,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (_canEditContent) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _editLevel(level),
                        icon: const Icon(Icons.tune),
                        label: const Text('تحرير المستوى والوحدات'),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: () => _addLesson(level),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة درس'),
                      ),
                    ),
                  ],
                  if (_authoringMessage != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(_authoringMessage!),
                    ),
                  if (_canEditContent) ...[
                    Text('جلسات Google Meet', style: Theme.of(context).textTheme.titleLarge),
                    OutlinedButton.icon(
                      onPressed: () => _addLiveSession(level),
                      icon: const Icon(Icons.video_call_outlined),
                      label: const Text('جدولة جلسة مباشرة'),
                    ),
                    ..._liveSessionTiles(
                      (level['liveSessions'] as List? ?? const [])
                          .whereType<Map>()
                          .map((item) => Map<String, dynamic>.from(item))
                          .where((item) => item['status'] == 'scheduled')
                          .toList(),
                    ),
                  ] else if (widget.enrollmentId != null)
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _liveSessions,
                      builder: (context, sessionsSnapshot) {
                        if (sessionsSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: LinearProgressIndicator(),
                          );
                        }
                        final sessions = sessionsSnapshot.data ?? const [];
                        if (sessions.isEmpty) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('الجلسات المباشرة', style: Theme.of(context).textTheme.titleLarge),
                            ..._liveSessionTiles(sessions),
                          ],
                        );
                      },
                    ),
                  ..._mediaActions(level['media']),
                  if (_canEditContent) ...[
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'video'),
                          icon: const Icon(Icons.video_call_outlined),
                          label: const Text('رفع فيديو للمستوى'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'pdf'),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('رفع PDF للمستوى'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _uploadMedia(level, 'image'),
                          icon: const Icon(Icons.image_outlined),
                          label: const Text('رفع صورة للمستوى'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  for (final unit in units) ...[
                    ..._mediaActions(unit['media']),
                    if (_canEditContent)
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'video', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.video_call_outlined),
                            label: const Text('فيديو للوحدة'),
                          ),
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'pdf', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                            label: const Text('PDF للوحدة'),
                          ),
                          TextButton.icon(
                            onPressed: () => _uploadMedia(level, 'image', unitId: unit['id'].toString()),
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('صورة للوحدة'),
                          ),
                        ],
                      ),
                    Text(_localizedText(unit['title']) ?? 'الوحدة',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    for (final rawLesson in (unit['lessons'] as List? ?? const []))
                      if (rawLesson is Map)
                        Card(
                          child: ExpansionTile(
                            leading: const Icon(Icons.play_lesson_outlined),
                            title: Text(_localizedText(rawLesson['title']) ?? 'درس'),
                            subtitle: Text('الحالة: ${rawLesson['status'] ?? 'draft'}'),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final block in ((rawLesson['content'] as Map?)?['blocks'] as List? ?? const []))
                                      if (block is Map)
                                        _buildLessonContentBlock(block),
                                    ..._mediaActions(rawLesson['media'], lessonId: rawLesson['id'].toString()),
                                    if (_canEditContent)
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'video', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.video_call_outlined),
                                            label: const Text('فيديو للدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'pdf', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.picture_as_pdf_outlined),
                                            label: const Text('PDF للدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _uploadMedia(level, 'image', lessonId: rawLesson['id'].toString()),
                                            icon: const Icon(Icons.image_outlined),
                                            label: const Text('صورة للدرس'),
                                          ),
                                        ],
                                      ),
                                    if (_canEditContent)
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: () => _editLessonStructured(level, Map<String, dynamic>.from(rawLesson)),
                                            icon: const Icon(Icons.edit_note_outlined),
                                            label: const Text('محرر الدرس'),
                                          ),
                                          TextButton.icon(
                                            onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                            icon: const Icon(Icons.code_outlined),
                                            label: const Text('تحرير JSON متقدم'),
                                          ),
                                        ],
                                      ),
                                    if (!_canEditContent)
                                      FilledButton.tonalIcon(
                                        onPressed: () => _markLessonCompleted(rawLesson['id'].toString()),
                                        icon: const Icon(Icons.check_circle_outline),
                                        label: const Text('تحديد الدرس كمكتمل'),
                                      ),
                                    if ((rawLesson['assessmentRefs'] as List? ?? const []).isNotEmpty)
                                      Text('الاختبارات المرتبطة: ${(rawLesson['assessmentRefs'] as List).length}'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    const SizedBox(height: 16),
                  ],
                  if (_canEditContent)
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        onPressed: () => _addAssessment(level),
                        icon: const Icon(Icons.add_task_outlined),
                        label: const Text('إنشاء اختبار جديد'),
                      ),
                    ),
                  if (assessments.isNotEmpty) ...[
                    Text('اختبارات المستوى', style: Theme.of(context).textTheme.titleLarge),
                    for (final assessment in assessments)
                      ListTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localizedText(assessment['title']) ?? assessment['id'].toString()),
                        subtitle: Text('${(assessment['questions'] as List? ?? const []).length} أسئلة • الإصدار ${assessment['version'] ?? 1}'),
                        trailing: _canEditContent
                            ? IconButton(
                                tooltip: 'تحرير الاختبار',
                                onPressed: () => _editAssessment(level, assessment),
                                icon: const Icon(Icons.edit_outlined),
                              )
                            : const Icon(Icons.chevron_left),
                        onTap: _canEditContent ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AssessmentPage(
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            levelId: widget.levelId,
                            assessment: assessment,
                          ),
                        )),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      );
}



class _PrivateLessonImage extends StatefulWidget {
  const _PrivateLessonImage({required this.assetId, required this.title});

  final String assetId;
  final String title;

  @override
  State<_PrivateLessonImage> createState() => _PrivateLessonImageState();
}

class _PrivateLessonImageState extends State<_PrivateLessonImage> {
  late final Future<String> _streamUrl = _loadStreamUrl();

  Future<String> _loadStreamUrl() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول لعرض الصورة التعليمية.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/media/${widget.assetId}/access'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر فتح الصورة');
    }
    return (body as Map)['streamUrl'].toString();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _streamUrl,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return ListTile(
          leading: const Icon(Icons.image_not_supported_outlined),
          title: Text(widget.title),
          subtitle: const Text('تعذر تحميل الصورة أو لا تملك صلاحية الوصول إليها'),
        );
      }
      if (!snapshot.hasData) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                snapshot.data!,
                width: double.infinity,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Text('تعذر عرض الصورة التعليمية'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class VideoPlayerPage extends StatefulWidget {
  const VideoPlayerPage({
    required this.title,
    required this.streamUrl,
    this.academyId,
    this.courseId,
    this.levelId,
    this.lessonId,
    this.enrollmentId,
    this.accessToken,
    super.key,
  });

  final String title;
  final String streamUrl;
  final String? academyId;
  final String? courseId;
  final String? levelId;
  final String? lessonId;
  final String? enrollmentId;
  final String? accessToken;

  @override
  State<VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<VideoPlayerPage> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialized;
  DateTime _lastProgressWrite = DateTime.fromMillisecondsSinceEpoch(0);
  bool _savingProgress = false;
  bool _progressWriteQueued = false;
  bool _progressCompletionQueued = false;

  bool get _canTrackProgress =>
      widget.academyId != null && widget.courseId != null &&
      widget.levelId != null && widget.lessonId != null &&
      widget.enrollmentId != null && widget.accessToken != null;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.streamUrl));
    _controller.addListener(_handlePlaybackChange);
    _initialized = _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    await _controller.initialize();
    if (_canTrackProgress) unawaited(_restorePlaybackPosition());
  }

  Future<void> _restorePlaybackPosition() async {
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/${widget.enrollmentId}/progress',
      ).replace(queryParameters: {
        'academyId': widget.academyId!,
        'courseId': widget.courseId!,
        'levelId': widget.levelId!,
        'lessonId': widget.lessonId!,
      });
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer ${widget.accessToken}',
      }).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return;
      final progress = jsonDecode(utf8.decode(response.bodyBytes));
      if (progress is! Map || progress['state'] == 'completed') return;
      final seconds = (progress['lastPositionSeconds'] as num?)?.toInt() ?? 0;
      final duration = _controller.value.duration;
      if (seconds > 0 && seconds < duration.inSeconds - 2) {
        await _controller.seekTo(Duration(seconds: seconds));
      }
    } catch (_) {
      // A progress lookup failure must never prevent the lesson video from opening.
    }
  }

  void _handlePlaybackChange() {
    if (!_canTrackProgress || !_controller.value.isInitialized) return;
    final value = _controller.value;
    if (value.isPlaying) {
      if (DateTime.now().difference(_lastProgressWrite) >= const Duration(seconds: 15)) {
        _savePlaybackProgress();
      }
    } else if (value.isInitialized && value.position > Duration.zero) {
      _savePlaybackProgress(force: true, completed: value.isCompleted);
    }
  }

  Future<void> _savePlaybackProgress({bool force = false, bool completed = false}) async {
    if (!_canTrackProgress || _savingProgress || !_controller.value.isInitialized) {
      if (_savingProgress) {
        _progressWriteQueued = true;
        _progressCompletionQueued = _progressCompletionQueued || completed;
      }
      return;
    }
    if (!force && DateTime.now().difference(_lastProgressWrite) < const Duration(seconds: 15)) return;
    final durationMs = _controller.value.duration.inMilliseconds;
    if (durationMs <= 0) return;
    final position = _controller.value.position;
    final percent = lessonPlaybackPercent(position, _controller.value.duration, completed: completed);
    _savingProgress = true;
    _lastProgressWrite = DateTime.now();
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/${widget.enrollmentId}/progress'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ${widget.accessToken}',
        },
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'levelId': widget.levelId,
          'lessonId': widget.lessonId,
          'state': completed ? 'completed' : 'in_progress',
          'progressPercent': percent,
          'lastPositionSeconds': position.inSeconds,
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 204 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر مزامنة تقدم مشاهدة الفيديو')),
        );
      }
    } catch (_) {
      // Playback remains uninterrupted; the next checkpoint retries synchronization.
    } finally {
      _savingProgress = false;
      if (_progressWriteQueued) {
        final completed = _progressCompletionQueued;
        _progressWriteQueued = false;
        _progressCompletionQueued = false;
        if (mounted) _savePlaybackProgress(force: true, completed: completed);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handlePlaybackChange);
    if (_canTrackProgress && _controller.value.isInitialized && _controller.value.position > Duration.zero) {
      _savePlaybackProgress(force: true, completed: _controller.value.isCompleted);
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: FutureBuilder<void>(
            future: _initialized,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                if (snapshot.hasError) return Center(child: Text('تعذر تشغيل الفيديو: ${snapshot.error}'));
                return const Center(child: CircularProgressIndicator());
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AspectRatio(
                        aspectRatio: _controller.value.aspectRatio > 0
                            ? _controller.value.aspectRatio : 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            VideoPlayer(_controller),
                            Positioned(
                              right: 14,
                              bottom: 14,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.45),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Text(
                                      'Academiyat • محتوى تعليمي',
                                      style: TextStyle(color: Colors.white, fontSize: 12),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      VideoProgressIndicator(
                        _controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      ),
                      IconButton.filledTonal(
                        iconSize: 32,
                        onPressed: () => setState(() {
                          _controller.value.isPlaying ? _controller.pause() : _controller.play();
                        }),
                        icon: Icon(_controller.value.isPlaying ? Icons.pause : Icons.play_arrow),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
}

class AssessmentPage extends StatefulWidget {
  const AssessmentPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    required this.assessment,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String? levelId;
  final Map<String, dynamic> assessment;

  @override
  State<AssessmentPage> createState() => _AssessmentPageState();
}

class _AssessmentPageState extends State<AssessmentPage> {
  final Map<String, Set<String>> _answers = {};
  bool _submitting = false;
  Map<String, dynamic>? _result;
  String? _error;
  List<Map<String, dynamic>> _attemptHistory = [];
  bool _loadingHistory = false;

  @override
  void initState() {
    super.initState();
    _loadAttemptHistory();
  }

  Future<void> _loadAttemptHistory() async {
    if (_loadingHistory) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) return;
    if (mounted) setState(() => _loadingHistory = true);
    try {
      final assessmentId = widget.assessment['id'].toString();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/assessments/$assessmentId/attempts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return;
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final rows = body is Map ? body['attempts'] : null;
      if (mounted && rows is List) {
        setState(() => _attemptHistory = rows.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // History is supplementary; it must not block assessment completion.
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final questions = (widget.assessment['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final missing = missingAssessmentQuestionIds(questions, _answers);
    if (missing.isNotEmpty) {
      setState(() => _error = 'أجب عن جميع الأسئلة قبل إرسال الاختبار (' + missing.length.toString() + ' متبقية)');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) {
      setState(() => _error = 'سجّل الدخول والتحق بالدورة قبل تقديم الاختبار');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final answers = _answers.map((key, value) => MapEntry(key, value.toList()));
      final assessmentId = widget.assessment['id'].toString();
      final response = await http.post(
        Uri.parse(widget.levelId == null
            ? '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/assessments/$assessmentId/attempts'
            : '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments/$assessmentId/attempts'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'answers': answers}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر تصحيح الاختبار');
      }
      if (mounted) setState(() => _result = Map<String, dynamic>.from(body as Map));
      await _loadAttemptHistory();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final questions = (widget.assessment['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_localizedText(widget.assessment['title']) ?? 'الاختبار')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (var index = 0; index < questions.length; index++) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${index + 1}. ${_localizedText(questions[index]['prompt']) ?? 'السؤال'}',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (questions[index]['type'] == 'short_answer')
                        TextField(
                          decoration: const InputDecoration(
                            labelText: 'اكتب إجابتك',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: _result != null ? null : (value) => setState(() {
                            _answers[questions[index]['id'].toString()] = {value};
                          }),
                        )
                      else
                      for (final rawOption in (questions[index]['options'] as List? ?? const []))
                        if (rawOption is Map)
                          if (questions[index]['type'] == 'multiple_choice'
                              || questions[index]['type'] == 'multiple_select')
                            CheckboxListTile(
                              value: _answers[questions[index]['id'].toString()]
                                      ?.contains(rawOption['id'].toString()) ?? false,
                              title: Text(_localizedText(rawOption['text']) ?? ''),
                              onChanged: _result != null ? null : (checked) {
                                setState(() {
                                  final questionId = questions[index]['id'].toString();
                                  final selected = _answers[questionId] ?? <String>{};
                                  if (checked == true) {
                                    selected.add(rawOption['id'].toString());
                                  } else {
                                    selected.remove(rawOption['id'].toString());
                                  }
                                  _answers[questionId] = selected;
                                });
                              },
                            )
                          else
                            RadioListTile<String>(
                              value: rawOption['id'].toString(),
                              groupValue: _answers[questions[index]['id'].toString()]?.isNotEmpty == true
                                  ? _answers[questions[index]['id'].toString()]!.first
                                  : null,
                              title: Text(_localizedText(rawOption['text']) ?? ''),
                              onChanged: _result != null ? null : (value) {
                                if (value != null) setState(() =>
                                    _answers[questions[index]['id'].toString()] = {value});
                              },
                            ),
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_attemptHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('سجل محاولاتك السابقة', style: Theme.of(context).textTheme.titleMedium),
              if (_loadingHistory) const LinearProgressIndicator(),
              for (final attempt in _attemptHistory)
                Card(
                  child: ListTile(
                    leading: Icon(attempt['passed'] == true
                        ? Icons.verified_outlined : Icons.history),
                    title: Text('النتيجة: ${attempt['score'] ?? '—'} من ${attempt['maxScore'] ?? '—'}'),
                    subtitle: Text('الإصدار ${attempt['assessmentVersion'] ?? '—'} • ${attempt['passed'] == true ? 'ناجح' : 'لم يجتز'}'),
                  ),
                ),
            ],
            if (_result != null)
              Card(
                child: ListTile(
                  leading: Icon(
                    _result!['passed'] == true ? Icons.verified_outlined : Icons.info_outline,
                  ),
                  title: Text(_result!['passed'] == true ? 'اجتزت الاختبار' : 'لم تحقق درجة النجاح'),
                  subtitle: Text('النتيجة: ${_result!['score']} من ${_result!['maxScore']} • حد النجاح ${_result!['passThresholdPercent']}%'),
                ),
              ),
            FilledButton(
              onPressed: _submitting || _result != null ? null : _submit,
              child: _submitting
                  ? const CircularProgressIndicator()
                  : const Text('إرسال الإجابات والتصحيح'),
            ),
          ],
        ),
      ),
    );
  }
}

const _tokenStorage = FlutterSecureStorage();

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _academyId = TextEditingController();
  bool _registerMode = false;
  bool _busy = false;
  String? _error;
  String? _notice;
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _academyId.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode == 200 && mounted) {
        setState(() => _profile = Map<String, dynamic>.from(jsonDecode(response.body) as Map));
      } else if (response.statusCode == 401) {
        await _tokenStorage.delete(key: 'access_token');
      }
    } catch (_) {
      // Keep the screen usable when the API is temporarily offline.
    }
  }

  Future<void> _login() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': _email.text.trim(), 'password': _password.text}),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(code?.toString() ?? 'تعذر تسجيل الدخول (HTTP ${response.statusCode})');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      final accessToken = data['accessToken'] as String;
      await _tokenStorage.write(key: 'access_token', value: accessToken);
      final profileResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 12));
      if (profileResponse.statusCode != 200) throw Exception('تعذر تحميل الملف الشخصي بعد الدخول.');
      if (!mounted) return;
      setState(() => _profile = Map<String, dynamic>.from(jsonDecode(profileResponse.body) as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }



  Future<void> _register() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': _email.text.trim(),
          'password': _password.text,
          'academyId': _academyId.text.trim(),
        }),
      ).timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final reason = decoded is Map ? decoded['title'] ?? decoded['code'] : null;
        throw Exception(reason?.toString() ?? 'تعذر إنشاء الحساب (HTTP ${response.statusCode})');
      }
      final data = Map<String, dynamic>.from(decoded as Map);
      final accessToken = data['accessToken'] as String;
      await _tokenStorage.write(key: 'access_token', value: accessToken);
      final profileResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/auth/me'),
        headers: {'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 12));
      if (profileResponse.statusCode != 200) throw Exception('تم إنشاء الحساب لكن تعذر تحميل الملف الشخصي.');
      if (mounted) {
        setState(() {
          _profile = Map<String, dynamic>.from(jsonDecode(profileResponse.body) as Map);
          _error = null;
          _notice = data['membershipStatus'] == 'pending'
              ? 'تم إنشاء الحساب. طلب الانضمام ينتظر موافقة إدارة الأكاديمية.'
              : 'تم إنشاء الحساب والانضمام إلى الأكاديمية بنجاح.';
          _registerMode = false;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final replacement = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تغيير كلمة المرور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'كلمة المرور الحالية'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: replacement,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة (12 محرفاً على الأقل)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      current.dispose();
      replacement.dispose();
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/auth/change-password'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'currentPassword': current.text,
          'newPassword': replacement.text,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 204) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر تغيير كلمة المرور');
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تحديث كلمة المرور بنجاح')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      current.dispose();
      replacement.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    await _tokenStorage.delete(key: 'access_token');
    if (mounted) setState(() => _profile = null);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('الحساب الشخصي')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _profile != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const CircleAvatar(radius: 34, child: Icon(Icons.person, size: 34)),
                          const SizedBox(height: 16),
                          Text(_profile!['email']?.toString() ?? '',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 8),
                          Text('الدور: ${_profile!['role'] ?? 'student'}', textAlign: TextAlign.center),
                          if (_profile!['role'] == 'super_admin') ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => const AdminDashboardPage(),
                              )),
                              icon: const Icon(Icons.admin_panel_settings_outlined),
                              label: const Text('لوحة المدير العام'),
                            ),
                          ] else if ((_profile!['memberships'] as List? ?? const []).whereType<Map>().any((item) =>
                              item['status'] == 'active'
                              && (item['role'] == 'academy_admin' || item['role'] == 'instructor'))) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => AcademyWorkspacePage(
                                  memberships: (_profile!['memberships'] as List)
                                      .whereType<Map>()
                                      .where((item) => item['status'] == 'active'
                                          && (item['role'] == 'academy_admin' || item['role'] == 'instructor'))
                                      .map((item) => Map<String, dynamic>.from(item))
                                      .toList(),
                                ),
                              )),
                              icon: const Icon(Icons.school_outlined),
                              label: const Text('مساحة عمل الأكاديميات'),
                            ),
                          ],
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => const CreatorWorkspacePage(),
                            )),
                            icon: const Icon(Icons.video_library_outlined),
                            label: const Text('مساحة المدرس وصانع المحتوى'),
                          ),
                          if ((_profile!['memberships'] as List? ?? const []).whereType<Map>().any((item) =>
                              item['role'] == 'student' && item['status'] == 'active')) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => const StudentLearningPage(),
                              )),
                              icon: const Icon(Icons.auto_stories_outlined),
                              label: const Text('تعلمي ودوراتي'),
                            ),
                          ],
                          const SizedBox(height: 24),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _changePassword,
                            icon: const Icon(Icons.password_outlined),
                            label: const Text('تغيير كلمة المرور'),
                          ),
                          if (_notice != null) ...[
                            const SizedBox(height: 12),
                            Text(_notice!),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ],
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _logout,
                            icon: const Icon(Icons.logout),
                            label: const Text('تسجيل الخروج'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('تسجيل الدخول', style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 8),
                          Text(
                            _registerMode
                                ? 'أنشئ حساباً جديداً أو استخدم حسابك الحالي للانضمام إلى أكاديمية أخرى.'
                                : 'استخدم بريدك الإلكتروني وكلمة المرور للوصول إلى حسابك.',
                          ),
                          const SizedBox(height: 24),
                          if (_registerMode) ...[
                            TextField(
                              controller: _academyId,
                              decoration: const InputDecoration(
                                labelText: 'معرّف الأكاديمية',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(Icons.school_outlined),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          TextField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.username, AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'البريد الإلكتروني',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.email_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _password,
                            obscureText: true,
                            autofillHints: const [AutofillHints.password],
                            onSubmitted: (_) => _registerMode ? _register() : _login(),
                            decoration: const InputDecoration(
                              labelText: 'كلمة المرور',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.lock_outline),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _busy ? null : (_registerMode ? _register : _login),
                            child: _busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Text(_registerMode ? 'إنشاء الحساب' : 'دخول'),
                          ),
                          TextButton(
                            onPressed: _busy ? null : () => setState(() {
                              _registerMode = !_registerMode;
                              _error = null;
                              _notice = null;
                            }),
                            child: Text(_registerMode ? 'لدي حساب بالفعل — تسجيل الدخول' : 'إنشاء حساب أو الانضمام لأكاديمية'),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
}


class CreatorContentReviewPage extends StatefulWidget {
  const CreatorContentReviewPage({super.key});
  @override
  State<CreatorContentReviewPage> createState()=>_CreatorContentReviewPageState();
}

class _CreatorContentReviewPageState extends State<CreatorContentReviewPage>{
  bool _busy=false;
  String? _error;
  List<Map<String,dynamic>> _courses=[];
  List<Map<String,dynamic>> _playlists=[];
  List<Map<String,dynamic>> _channels=[];

  @override
  void initState(){super.initState();_load();}

  Future<String> _authToken() async{
    final token=await _tokenStorage.read(key:'access_token');
    if(token==null||token.isEmpty)throw Exception('سجّل الدخول بحساب المدير العام.');
    return token;
  }

  Future<void> _load() async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final token=await _authToken();
      final headers={'Authorization':'Bearer $token'};
      final responses=await Future.wait([
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-courses/submissions'),headers:headers),
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-playlists/submissions'),headers:headers),
        http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-youtube-channels/submissions'),headers:headers),
      ]);
      final courseData=jsonDecode(utf8.decode(responses[0].bodyBytes));
      final playlistData=jsonDecode(utf8.decode(responses[1].bodyBytes));
      final channelData=jsonDecode(utf8.decode(responses[2].bodyBytes));
      if(responses.any((response)=>response.statusCode!=200)){
        final failedIndex=responses.indexWhere((response)=>response.statusCode!=200);
        final failed=failedIndex==0?courseData:failedIndex==1?playlistData:channelData;
        throw Exception(failed is Map?failed['code']??failed['title']:'تعذر تحميل طلبات المراجعة');
      }
      if(mounted)setState((){
        _courses=(courseData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
        _playlists=(playlistData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
        _channels=(channelData as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      });
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _review(String kind,Map<String,dynamic> item,String status) async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final token=await _authToken();
      final id=item['id'].toString();
      final path=kind=='course'
          ? '/api/v1/admin/creator-courses/$id/review'
          : kind=='playlist'
              ? '/api/v1/admin/creator-playlists/$id/review'
              : '/api/v1/admin/creator-youtube-channels/$id/review';
      final response=await http.post(Uri.parse('$apiBaseUrl$path'),
        headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},
        body:jsonEncode({'status':status})).timeout(const Duration(seconds:20));
      final decoded=response.body.isEmpty?{}:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200){
        throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر حفظ قرار المراجعة');
      }
      if(mounted)setState((){
        if(kind=='course'){
          _courses.removeWhere((entry)=>entry['id'].toString()==id);
        }else if(kind=='playlist'){
          _playlists.removeWhere((entry)=>entry['id'].toString()==id);
        }else{
          _channels.removeWhere((entry)=>entry['id'].toString()==id);
        }
      });
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }

  Widget _reviewActions(String kind,Map<String,dynamic> item)=>Wrap(
    spacing:8,
    children:[
      FilledButton.icon(
        onPressed:_busy?null:()=>_review(kind,item,'published'),
        icon:const Icon(Icons.publish_outlined),
        label:const Text('نشر'),
      ),
      OutlinedButton.icon(
        onPressed:_busy?null:()=>_review(kind,item,'suspended'),
        icon:const Icon(Icons.block_outlined),
        label:const Text('رفض / تعليق'),
      ),
    ],
  );

  Widget _channelActions(Map<String,dynamic> channel)=>Wrap(
    spacing:8,
    children:[
      FilledButton.icon(
        onPressed:_busy?null:()=>_review('channel',channel,'verified'),
        icon:const Icon(Icons.verified_outlined),
        label:const Text('تأكيد ملكية القناة'),
      ),
      OutlinedButton.icon(
        onPressed:_busy?null:()=>_review('channel',channel,'rejected'),
        icon:const Icon(Icons.block_outlined),
        label:const Text('رفض التحقق'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مراجعة المحتوى المستقل'),
        actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        Text('قنوات YouTube بانتظار التحقق',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_channels.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد قنوات بانتظار التحقق.')),
        for(final channel in _channels)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(channel['channelTitle']?.toString()??'قناة YouTube',
              style:Theme.of(context).textTheme.titleMedium),
            Text('معرّف القناة: '+(channel['externalChannelId']?.toString()??'—')),
            SelectableText(channel['channelUrl']?.toString()??''),
            Text('مساحة المدرس: '+(channel['creatorProfileId']?.toString()??'—')),
            const SizedBox(height:8),
            _channelActions(channel),
          ]),
        )),
        const Divider(height:32),
        Text('الدورات المرسلة للمراجعة',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_courses.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد دورات معلقة.')),
        for(final course in _courses)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(course['title']?.toString()??'دورة تعليمية',
              style:Theme.of(context).textTheme.titleMedium),
            Text('معرّف الدورة: '+(course['id']?.toString()??'—')),
            Text('مساحة المدرس: '+(course['creatorWorkspaceId']?.toString()??'—')),
            Text('اللغة: '+(course['languageCode']?.toString()??'—')+
              ' • الإصدار: '+(course['version']?.toString()??'1')),
            const SizedBox(height:8),
            _reviewActions('course',course),
          ]),
        )),
        const Divider(height:32),
        Text('قوائم YouTube المرسلة للمراجعة',style:Theme.of(context).textTheme.titleLarge),
        if(!_busy&&_playlists.isEmpty)const Padding(
          padding:EdgeInsets.symmetric(vertical:12),child:Text('لا توجد قوائم معلقة.')),
        for(final playlist in _playlists)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(playlist['title']?.toString()??'قائمة تعليمية',
              style:Theme.of(context).textTheme.titleMedium),
            Text('رابط المصدر: '+(playlist['sourceUrl']?.toString()??'—')),
            Text('مساحة المدرس: '+(playlist['creatorWorkspaceId']?.toString()??'—')),
            const SizedBox(height:8),
            _reviewActions('playlist',playlist),
          ]),
        )),
      ]),
    ),
  );
}

class CreatorWorkspaceReviewPage extends StatefulWidget {
  const CreatorWorkspaceReviewPage({super.key});
  @override
  State<CreatorWorkspaceReviewPage> createState()=>_CreatorWorkspaceReviewPageState();
}
class _CreatorWorkspaceReviewPageState extends State<CreatorWorkspaceReviewPage>{
  bool _busy=false;
  String? _error;
  List<Map<String,dynamic>> _items=[];
  @override void initState(){super.initState();_load();}
  Future<String?> _token() async=>_tokenStorage.read(key:'access_token');
  Future<void> _load() async{
    setState(()=>_busy=true);
    try{
      final token=await _token();
      if(token==null)throw Exception('سجّل الدخول بحساب المدير العام.');
      final response=await http.get(Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/submissions'),
        headers:{'Authorization':'Bearer $token'}).timeout(const Duration(seconds:15));
      final decoded=jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200)throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحميل الطلبات');
      if(mounted)setState(()=>_items=(decoded as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _review(Map<String,dynamic> item,String status) async{
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final token=await _token();
      if(token==null)throw Exception('انتهت جلسة الدخول.');
      final id=item['id'].toString();
      final response=await http.post(Uri.parse('$apiBaseUrl/api/v1/admin/creator-workspaces/$id/review'),
        headers:{'Authorization':'Bearer $token','Content-Type':'application/json'},
        body:jsonEncode({'status':status})).timeout(const Duration(seconds:15));
      final decoded=response.body.isEmpty?{}:jsonDecode(utf8.decode(response.bodyBytes));
      if(response.statusCode!=200)throw Exception(decoded is Map?decoded['code']??decoded['title']:'تعذر تحديث الطلب');
      await _load();
    }catch(e){if(mounted)setState(()=>_error=e.toString().replaceFirst('Exception: ',''));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مراجعة طلبات المدرسين'),
        actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(!_busy&&_items.isEmpty)const Center(child:Padding(
          padding:EdgeInsets.all(24),child:Text('لا توجد طلبات معلقة للمراجعة.'))),
        for(final item in _items)Card(child:Padding(
          padding:const EdgeInsets.all(12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(item['publicSlug']?.toString()??'مساحة مدرس',
              style:Theme.of(context).textTheme.titleLarge),
            Text('معرّف صاحب الطلب: '+(item['userId']?.toString()??'—')),
            Text('أنواع النشاط: '+((item['creatorTypes'] as List? ?? const []).join('، '))),
            Text('تاريخ الطلب: '+(item['createdAt']?.toString()??'—')),
            const SizedBox(height:10),
            Wrap(spacing:8,children:[
              FilledButton.icon(onPressed:_busy?null:()=>_review(item,'active'),
                icon:const Icon(Icons.check_circle_outline),label:const Text('قبول وتفعيل')),
              OutlinedButton.icon(onPressed:_busy?null:()=>_review(item,'suspended'),
                icon:const Icon(Icons.block_outlined),label:const Text('رفض / تعليق')),
            ]),
          ]),
        )),
      ]),
    ));
}

class _CreatorQuestionDraft {
  final prompt = TextEditingController();
  final options = TextEditingController();
  final correctAnswers = TextEditingController();
  final points = TextEditingController(text: '1');
  String type = 'single_choice';

  void dispose() {
    prompt.dispose();
    options.dispose();
    correctAnswers.dispose();
    points.dispose();
  }
}

class _CreatorLessonBlockDraft {
  final content = TextEditingController();
  final contentEn = TextEditingController();
  String type = 'text';

  void dispose() {
    content.dispose();
    contentEn.dispose();
  }
}

class CreatorEarningsPage extends StatefulWidget {
  const CreatorEarningsPage({super.key});

  @override
  State<CreatorEarningsPage> createState() => _CreatorEarningsPageState();
}

class _CreatorEarningsPageState extends State<CreatorEarningsPage> {
  final _currency = TextEditingController(text: 'USD');
  final _amountMinor = TextEditingController();
  final _provider = TextEditingController(text: 'sandbox');
  final _destinationReference = TextEditingController();
  bool _busy = false;
  int? _availableMinor;
  List<Map<String, dynamic>> _ledger = [];
  List<Map<String, dynamic>> _payoutRequests = [];
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadBalance();
  }

  @override
  void dispose() {
    _currency.dispose();
    _amountMinor.dispose();
    _provider.dispose();
    _destinationReference.dispose();
    super.dispose();
  }

  Future<String> _accessToken() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _loadBalance() async {
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _accessToken();
      final currency = _currency.text.trim().toUpperCase();
      final uri = Uri.parse('$apiBaseUrl/api/v1/creator/earnings/balance')
          .replace(queryParameters: {'currencyCode': currency});
      final response = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() =>
          _availableMinor = (decoded['availableMinor'] as num?)?.toInt() ?? 0);
      await _loadLedger(token, currency);
      await _loadPayoutRequests(token);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLedger(String token, String currency) async {
    final uri = Uri.parse('$apiBaseUrl/api/v1/creator/earnings/ledger')
        .replace(queryParameters: {'currencyCode': currency, 'limit': '50'});
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
    }).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? 'HTTP ${response.statusCode}'
          : 'HTTP ${response.statusCode}');
    }
    if (mounted) setState(() => _ledger = (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList());
  }

  Future<void> _loadPayoutRequests(String token) async {
    final uri = Uri.parse('$apiBaseUrl/api/v1/creator/payouts')
        .replace(queryParameters: {'limit': '50'});
    final response = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
    }).timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(decoded is Map
          ? decoded['code'] ?? 'HTTP ${response.statusCode}'
          : 'HTTP ${response.statusCode}');
    }
    if (mounted) setState(() => _payoutRequests = (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList());
  }

  Future<void> _requestPayout() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final amount = int.tryParse(_amountMinor.text.trim());
      final currency = _currency.text.trim().toUpperCase();
      final destination = _destinationReference.text.trim();
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
        throw Exception('أدخل رمز عملة صحيحاً من ثلاثة أحرف.');
      }
      if (amount == null || amount <= 0) {
        throw Exception('أدخل مبلغاً موجباً بأصغر وحدة للعملة.');
      }
      if (destination.isEmpty || destination.length > 200) {
        throw Exception('أدخل مرجع وجهة الدفع لدى مزود الخدمة، وليس رقم حسابك المصرفي.');
      }
      final token = await _accessToken();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/payouts'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'currencyCode': currency,
          'amountMinor': amount,
          'payoutProvider': _provider.text.trim(),
          'destinationReference': destination,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم إرسال طلب السحب للمراجعة. الحالة: ${decoded['status'] ?? 'pending'}');
      await _loadBalance();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController controller, String label,
          {TextInputType keyboard = TextInputType.text}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          keyboardType: keyboard,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('الأرباح وطلبات السحب'),
        actions: [
          IconButton(
            tooltip: 'تحديث الرصيد',
            onPressed: _busy ? null : _loadBalance,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('الرصيد المتاح', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    _availableMinor == null
                        ? '—'
                        : '${_availableMinor} ${_currency.text.trim().toUpperCase()} (بوحدات العملة الصغرى)',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('سجل الأرباح والعمولات', style: Theme.of(context).textTheme.titleLarge),
          const Text('جميع المبالغ معروضة بأصغر وحدة للعملة، مثل السنت أو القرش.'),
          const SizedBox(height: 8),
          if (_ledger.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('لا توجد قيود أرباح مسجلة بهذه العملة حتى الآن.'),
              ),
            ),
          for (final entry in _ledger)
            Card(
              child: ListTile(
                title: Text(
                  '${entry['status'] == 'reversed' ? '−' : '+'}${entry['creatorAmountMinor']} ${entry['currencyCode']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'الإجمالي: ${entry['grossAmountMinor']} • عمولة المنصة: ${entry['platformAmountMinor']} • الحالة: ${entry['status']}\n'
                  'تاريخ التسجيل: ${entry['createdAt']}',
                ),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 16),
          Text('سجل طلبات السحب', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_payoutRequests.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('لم ترسل طلبات سحب حتى الآن.'),
              ),
            ),
          for (final payout in _payoutRequests)
            Card(
              child: ListTile(
                title: Text(
                  '${payout['amountMinor']} ${payout['currencyCode']} • ${payout['status']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'مزود الدفع: ${payout['payoutProvider']}\n'
                  'تاريخ الطلب: ${payout['createdAt']}'
                  '${payout['providerPayoutReference'] == null ? '' : '\\nمرجع التحويل: ${payout['providerPayoutReference']}'}',
                ),
                isThreeLine: true,
              ),
            ),
          const SizedBox(height: 16),
          Text('طلب سحب جديد', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _field(_currency, 'رمز العملة (مثل USD أو TRY)'),
          _field(_amountMinor, 'المبلغ بأصغر وحدة للعملة', keyboard: TextInputType.number),
          _field(_provider, 'مزود الدفع'),
          _field(_destinationReference, 'مرجع وجهة الدفع لدى المزود'),
          const Text(
            'أدخل مرجعاً صادراً عن مزود الدفع فقط. لا تدخل رقم بطاقة أو كلمة مرور أو بيانات مصرفية هنا. إرسال الطلب لا يعني تنفيذ تحويل مالي؛ يخضع الطلب لمراجعة الإدارة وتوفر مزود دفع فعلي.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _requestPayout,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: const Text('إرسال طلب السحب'),
          ),
          if (_message != null)
            Card(child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_message!),
            )),
        ],
      ),
    ),
  );
}

class CreatorWorkspacePage extends StatefulWidget {
  const CreatorWorkspacePage({super.key});
  @override
  State<CreatorWorkspacePage> createState() => _CreatorWorkspacePageState();
}

class _CreatorWorkspacePageState extends State<CreatorWorkspacePage> {
  final _educatorName = TextEditingController();
  final _educatorBio = TextEditingController();
  final _slug = TextEditingController();
  final _courseTitle = TextEditingController();
  final _courseDescription = TextEditingController();
  final _editCourseTitleAr = TextEditingController();
  final _editCourseTitleEn = TextEditingController();
  final _editCourseDescriptionAr = TextEditingController();
  final _editCourseDescriptionEn = TextEditingController();
  final _levelTitle = TextEditingController();
  final _unitTitle = TextEditingController();
  final _unitTitleEn = TextEditingController();
  final _editUnitTitleAr = TextEditingController();
  final _editUnitTitleEn = TextEditingController();
  String? _editingUnitId;
  final _lessonTitle = TextEditingController();
  final _lessonTitleEn = TextEditingController();
  final List<_CreatorLessonBlockDraft> _lessonBlocks = [_CreatorLessonBlockDraft()];
  final _assessmentTitle = TextEditingController();
  final List<_CreatorQuestionDraft> _questionDrafts = [_CreatorQuestionDraft()];
  final _channelId = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelUrl = TextEditingController();
  final _playlistTitle = TextEditingController();
  final _playlistDescription = TextEditingController();
  final _playlistUrl = TextEditingController();
  final _videoUrl = TextEditingController();
  final _videoTitle = TextEditingController();
  final _videoDescription = TextEditingController();
  final Set<String> _creatorTypes = {
    'independent_teacher',
    'youtube_educator',
  };

  bool _busy = false;
  String? _error;
  String? _selectedCourseId;
  String? _selectedLevelId;
  String? _selectedUnitId;
  String? _editingLessonId;
  String? _selectedPlaylistId;
  Map<String, dynamic>? _workspace;
  List<Map<String, dynamic>> _courses = [];
  List<Map<String, dynamic>> _levels = [];
  List<Map<String, dynamic>> _assessments = [];
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _playlists = [];
  List<Map<String, dynamic>> _playlistItems = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    for (final controller in [
      _educatorName, _educatorBio, _slug, _courseTitle, _courseDescription,
      _editCourseTitleAr, _editCourseTitleEn, _editCourseDescriptionAr, _editCourseDescriptionEn,
      _levelTitle, _unitTitle, _unitTitleEn, _editUnitTitleAr, _editUnitTitleEn, _lessonTitle, _lessonTitleEn, _assessmentTitle, _channelId, _channelTitle,
      _channelUrl, _playlistTitle, _playlistDescription, _playlistUrl,
      _videoUrl, _videoTitle, _videoDescription,
    ]) {
      controller.dispose();
    }
    for (final question in _questionDrafts) {
      question.dispose();
    }
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Set<int> accepted = const {200},
  }) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    final headers = <String, String>{
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    final uri = Uri.parse('$apiBaseUrl$path');
    final response = switch (method) {
      'POST' => await http.post(uri, headers: headers,
          body: body == null ? null : jsonEncode(body)),
      'PUT' => await http.put(uri, headers: headers,
          body: body == null ? null : jsonEncode(body)),
      _ => await http.get(uri, headers: headers),
    }.timeout(const Duration(seconds: 20));
    final decoded = response.body.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (!accepted.contains(response.statusCode)) {
      final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
      throw Exception(code?.toString() ??
          ('تعذر تنفيذ الطلب (HTTP ' + response.statusCode.toString() + ')'));
    }
    return decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{'_data': decoded};
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final workspaceResult = await _request(
        'GET', '/api/v1/creator/workspace', accepted: {200, 404});
      final channelsResult = await _request('GET', '/api/v1/creator/channels');
      final playlistsResult = await _request('GET', '/api/v1/creator/playlists');
      final workspace = workspaceResult.containsKey('_data') ||
              workspaceResult['code'] == 'workspace_not_found'
          ? null
          : workspaceResult;
      final courseResult = workspace?['status'] == 'active'
          ? await _request('GET', '/api/v1/creator/courses')
          : <String, dynamic>{'_data': <dynamic>[]};
      if (!mounted) return;
      setState(() {
        _workspace = workspace;
        _channels = (channelsResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _playlists = (playlistsResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _courses = (courseResult['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      });
      if (_selectedPlaylistId != null) {
        await _loadPlaylistItems(_selectedPlaylistId!);
      }
      if (_selectedCourseId != null && workspace?['status'] == 'active') {
        await _loadLevels(_selectedCourseId!);
        await _loadAssessments(_selectedCourseId!);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveEducatorProfile() => _perform(() async {
    await _request('POST', '/api/v1/educator/profile', body: {
      'displayName': _educatorName.text.trim(),
      'biography': _educatorBio.text.trim(),
      'countryCode': null,
      'timeZone': null,
      'languages': ['ar'],
      'teachingModes': ['online'],
      'experienceYears': null,
      'publicProfile': true,
      'categoryCodes': [],
    }, accepted: {200});
  });

  Future<void> _createWorkspace() => _perform(() async {
    final result = await _request('POST', '/api/v1/creator/workspace', body: {
      'publicSlug': _slug.text.trim(),
      'creatorTypes': _creatorTypes.toList()..sort(),
    }, accepted: {201});
    if (mounted) setState(() => _workspace = result);
  });

  Future<void> _createCourse() => _perform(() async {
    final title = _courseTitle.text.trim();
    if (title.length < 2) throw Exception('أدخل عنواناً صحيحاً للدورة.');
    var courseId = title.toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_');
    while (courseId.startsWith('_')) {
      courseId = courseId.substring(1);
    }
    while (courseId.endsWith('_')) {
      courseId = courseId.substring(0, courseId.length - 1);
    }
    if (courseId.isEmpty) {
      courseId = 'course_' + DateTime.now().microsecondsSinceEpoch.toString();
    }
    final document = {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': courseId,
      'slug': courseId.replaceAll('_', '-'),
      'title': {'ar': title, 'en': title},
      'description': {
        'ar': _courseDescription.text.trim(),
        'en': _courseDescription.text.trim(),
      },
      'academic': {
        'stage': 'professional',
        'gradeOrYear': null,
        'subjectId': courseId,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'status': 'draft',
      'visibility': 'private',
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {
        'streamingOnly': true, 'allowDownload': false, 'watermark': true,
      },
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
      'contentVersion': 1,
    };
    await _request('POST', '/api/v1/creator/courses',
        body: {'courseDocument': document}, accepted: {201});
    _courseTitle.clear();
    _courseDescription.clear();
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  void _loadCourseMetadata(Map<String, dynamic> course) {
    final document = course['courseDocument'] is Map
        ? Map<String, dynamic>.from(course['courseDocument'] as Map)
        : <String, dynamic>{};
    final title = document['title'] is Map ? document['title'] as Map : const {};
    final description = document['description'] is Map
        ? document['description'] as Map : const {};
    _editCourseTitleAr.text = title['ar']?.toString() ?? course['title']?.toString() ?? '';
    _editCourseTitleEn.text = title['en']?.toString() ?? _editCourseTitleAr.text;
    _editCourseDescriptionAr.text = description['ar']?.toString() ?? course['description']?.toString() ?? '';
    _editCourseDescriptionEn.text = description['en']?.toString() ?? _editCourseDescriptionAr.text;
  }

  Future<void> _updateCourseMetadata(Map<String, dynamic> course) =>
      _perform(() async {
    final courseId = course['id']?.toString();
    if (courseId == null) throw Exception('الدورة غير محددة.');
    final titleAr = _editCourseTitleAr.text.trim();
    final titleEn = _editCourseTitleEn.text.trim();
    if (titleAr.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل اسم الدورة بالعربية والإنجليزية.');
    }
    final document = course['courseDocument'] is Map
        ? Map<String, dynamic>.from(jsonDecode(
            jsonEncode(course['courseDocument'])) as Map)
        : <String, dynamic>{};
    if (document.isEmpty) throw Exception('تعذر تحميل مستند الدورة.');
    document['title'] = {'ar': titleAr, 'en': titleEn};
    document['description'] = {
      'ar': _editCourseDescriptionAr.text.trim(),
      'en': _editCourseDescriptionEn.text.trim(),
    };
    await _request('PUT', '/api/v1/creator/courses/$courseId', body: {
      'expectedVersion': (course['version'] as num?)?.toInt() ?? 1,
      'courseDocument': document,
    }, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _submitCourse(Map<String, dynamic> course) => _perform(() async {
    await _request('POST',
        '/api/v1/creator/courses/' + course['id'].toString() + '/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/courses');
    if (mounted) {
      setState(() => _courses = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _loadLevels(String courseId) async {
    final result = await _request(
        'GET', '/api/v1/creator/courses/$courseId/levels');
    if (mounted) {
      setState(() => _levels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _createLevel() => _perform(() async {
    final courseId = _selectedCourseId;
    if (courseId == null) throw Exception('اختر دورة أولاً.');
    final title = _levelTitle.text.trim();
    if (title.length < 2) throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId = 'level_' + DateTime.now().microsecondsSinceEpoch.toString();
    final document = {
      'schemaVersion': '1.0.0',
      'documentType': 'level',
      'id': levelId,
      'courseId': courseId,
      'title': {'ar': title, 'en': title},
      'description': {'ar': '', 'en': ''},
      'units': [{
        'id': 'unit_01',
        'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
        'order': 0,
        'lessons': [],
      }],
      'assessments': [],
      'liveSessions': [],
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    };
    await _request('POST', '/api/v1/creator/courses/$courseId/levels',
        body: {'levelDocument': document}, accepted: {201});
    _levelTitle.clear();
    await _loadLevels(courseId);
  });

  Future<void> _createUnit() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر دورة ومستوى أولاً.');
    }
    final title = _unitTitle.text.trim();
    final titleEn = _unitTitleEn.text.trim();
    if (title.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل عنوان الوحدة بالعربية والإنجليزية.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    if (units.length >= 100) throw Exception('بلغ المستوى الحد الأقصى للوحدات.');
    final unitId = 'unit_' + DateTime.now().microsecondsSinceEpoch.toString();
    units.add({
      'id': unitId,
      'title': {'ar': title, 'en': titleEn},
      'order': units.length * 1000,
      'lessons': <Map<String, dynamic>>[],
    });
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    _unitTitle.clear();
    _unitTitleEn.clear();
    await _loadLevels(courseId);
    if (mounted) setState(() => _selectedUnitId = unitId);
  });

  Future<void> _loadAssessments(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/assessments');
    if(mounted)setState(()=>_assessments=(result['_data'] as List? ?? const [])
      .whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }

  void _addQuestionDraft()=>setState(()=>_questionDrafts.add(_CreatorQuestionDraft()));

  void _removeQuestionDraft(int index){
    if(_questionDrafts.length<=1)return;
    final removed=_questionDrafts.removeAt(index);
    removed.dispose();
    setState((){});
  }

  Future<void> _createAssessment()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_assessmentTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنوان الاختبار.');
    if(_questionDrafts.isEmpty||_questionDrafts.length>200)throw Exception('أضف سؤالاً واحداً على الأقل.');
    final questions=<Map<String,dynamic>>[];
    for(var index=0;index<_questionDrafts.length;index++){
      final draft=_questionDrafts[index];
      final prompt=draft.prompt.text.trim();
      final points=double.tryParse(draft.points.text.trim())??0;
      if(prompt.isEmpty||points<0)throw Exception('تحقق من نص السؤال ودرجته.');
      final question=<String,dynamic>{
        'id':'question_'+(index+1).toString().padLeft(2,'0'),
        'prompt':{'ar':prompt,'en':prompt},
        'type':draft.type,
        'points':points,
      };
      if(draft.type=='short_answer'){
        final answers=draft.correctAnswers.text.split('\n')
          .map((value)=>value.trim()).where((value)=>value.isNotEmpty).toList();
        if(answers.isEmpty)throw Exception('أدخل إجابة صحيحة واحدة على الأقل للسؤال القصير رقم '+(index+1).toString());
        question['correctTextAnswers']=answers;
      }else{
        final labels=draft.options.text.split('\n')
          .map((value)=>value.trim()).where((value)=>value.isNotEmpty).toList();
        if(labels.length<2||labels.length>10)throw Exception('يجب أن يحتوي سؤال الاختيار على 2 إلى 10 خيارات.');
        final indexes=draft.correctAnswers.text.split(',')
          .map((value)=>int.tryParse(value.trim())).whereType<int>().toList();
        if(indexes.isEmpty||indexes.any((value)=>value<1||value>labels.length)
          ||indexes.toSet().length!=indexes.length
          ||(draft.type=='single_choice'&&indexes.length!=1)){
          throw Exception('حدد أرقام الإجابات الصحيحة بصورة صحيحة للسؤال رقم '+(index+1).toString());
        }
        question['options']=[
          for(var optionIndex=0;optionIndex<labels.length;optionIndex++)
            {'id':'option_'+(optionIndex+1).toString().padLeft(2,'0'),
             'text':{'ar':labels[optionIndex],'en':labels[optionIndex]}}
        ];
        question['correctOptionIds']=[
          for(final answerIndex in indexes)
            'option_'+answerIndex.toString().padLeft(2,'0')
        ];
      }
      questions.add(question);
    }
    final assessment={
      'id':'assessment_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'scope':'course','status':'draft','version':1,
      'passThresholdPercent':60,'questions':questions,
    };
    await _request('POST','/api/v1/creator/courses/$courseId/assessments',
      body:{'assessment':assessment},accepted:{201});
    _assessmentTitle.clear();
    for(final draft in _questionDrafts){draft.dispose();}
    _questionDrafts
      ..clear()
      ..add(_CreatorQuestionDraft());
    await _loadAssessments(courseId);
  });

  void _addLessonBlock() =>
      setState(() => _lessonBlocks.add(_CreatorLessonBlockDraft()));

  void _removeLessonBlock(int index) {
    if (_lessonBlocks.length <= 1) return;
    final removed = _lessonBlocks.removeAt(index);
    removed.dispose();
    setState(() {});
  }

  void _loadUnitForEdit(Map<String, dynamic> unit) {
    final title = unit['title'] is Map ? unit['title'] as Map : const {};
    _editUnitTitleAr.text = title['ar']?.toString() ?? '';
    _editUnitTitleEn.text = title['en']?.toString() ?? _editUnitTitleAr.text;
    _editingUnitId = unit['id']?.toString();
  }

  Future<void> _updateUnitTitle() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    final unitId = _editingUnitId;
    if (courseId == null || levelId == null || unitId == null) {
      throw Exception('اختر الوحدة المراد تعديلها.');
    }
    final titleAr = _editUnitTitleAr.text.trim();
    final titleEn = _editUnitTitleEn.text.trim();
    if (titleAr.length < 2 || titleEn.length < 2) {
      throw Exception('أدخل عنوان الوحدة بالعربية والإنجليزية.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final index = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    if (index < 0) throw Exception('الوحدة لم تعد موجودة.');
    final unit = Map<String, dynamic>.from(units[index] as Map);
    unit['title'] = {'ar': titleAr, 'en': titleEn};
    units[index] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  Future<void> _moveUnit(String unitId, int delta) => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر الدورة والمستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final index = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= units.length) return;
    final moved = units.removeAt(index);
    units.insert(target, moved);
    for (var position = 0; position < units.length; position++) {
      if (units[position] is Map) {
        final item = Map<String, dynamic>.from(units[position] as Map);
        item['order'] = position * 1000;
        units[position] = item;
      }
    }
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  Future<void> _moveLesson(String unitId, String lessonId, int delta) =>
      _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر الدورة والمستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []).toList();
    final unitIndex = units.indexWhere((item) =>
        item is Map && item['id']?.toString() == unitId);
    if (unitIndex < 0) throw Exception('الوحدة غير موجودة.');
    final unit = Map<String, dynamic>.from(units[unitIndex] as Map);
    final lessons = (unit['lessons'] as List? ?? []).toList();
    final index = lessons.indexWhere((item) =>
        item is Map && item['id']?.toString() == lessonId);
    final target = index + delta;
    if (index < 0 || target < 0 || target >= lessons.length) return;
    final moved = lessons.removeAt(index);
    lessons.insert(target, moved);
    for (var position = 0; position < lessons.length; position++) {
      if (lessons[position] is Map) {
        final item = Map<String, dynamic>.from(lessons[position] as Map);
        item['order'] = position * 1000;
        lessons[position] = item;
      }
    }
    unit['lessons'] = lessons;
    units[unitIndex] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    await _loadLevels(courseId);
  });

  void _beginEditLesson(Map<String, dynamic> lesson) {
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks.clear();
    _lessonTitle.text = lesson['title'] is Map
        ? (lesson['title']['ar']?.toString() ?? '')
        : (lesson['title']?.toString() ?? '');
    _lessonTitleEn.text = lesson['title'] is Map
        ? ((lesson['title']['en']?.toString().trim().isNotEmpty ?? false)
            ? lesson['title']['en'].toString()
            : (lesson['title']['ar']?.toString() ?? ''))
        : (lesson['title']?.toString() ?? '');
    final blocks = (lesson['content'] is Map
            ? lesson['content']['blocks'] as List? : null) ?? const [];
    for (final raw in blocks) {
      if (raw is! Map) continue;
      final draft = _CreatorLessonBlockDraft();
      draft.type = raw['type']?.toString() ?? 'text';
      draft.content.text = draft.type == 'code'
          ? (raw['code']?.toString() ?? '')
          : (raw['text'] is Map
              ? (raw['text']['ar']?.toString() ?? '')
              : (raw['text']?.toString() ?? ''));
      draft.contentEn.text = raw['text'] is Map
          ? ((raw['text']['en']?.toString().trim().isNotEmpty ?? false)
              ? raw['text']['en'].toString()
              : (raw['text']['ar']?.toString() ?? ''))
          : (raw['text']?.toString() ?? '');
      _lessonBlocks.add(draft);
    }
    if (_lessonBlocks.isEmpty) _lessonBlocks.add(_CreatorLessonBlockDraft());
    setState(() => _editingLessonId = lesson['id']?.toString());
  }

  void _cancelEditLesson() {
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks
      ..clear()
      ..add(_CreatorLessonBlockDraft());
    _lessonTitle.clear();
    _lessonTitleEn.clear();
    setState(() => _editingLessonId = null);
  }

  Future<void> _createLesson() => _perform(() async {
    final courseId = _selectedCourseId;
    final levelId = _selectedLevelId;
    if (courseId == null || levelId == null) {
      throw Exception('اختر دورة ومستوى أولاً.');
    }
    final selected = _levels.firstWhere(
        (level) => level['id'].toString() == levelId);
    final expectedVersion = (selected['version'] as num?)?.toInt() ?? 1;
    final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(selected)) as Map);
    final units = (document['units'] as List? ?? []);
    if (units.isEmpty) throw Exception('لا توجد وحدة في هذا المستوى.');
    final unitIndex = units.indexWhere((item) => item is Map &&
        item['id']?.toString() == _selectedUnitId);
    final targetUnitIndex = unitIndex >= 0 ? unitIndex : 0;
    final unit = Map<String, dynamic>.from(units[targetUnitIndex] as Map);
    final lessons = (unit['lessons'] as List? ?? []).toList();
    final title = _lessonTitle.text.trim();
    final titleEn = _lessonTitleEn.text.trim();
    if (title.length < 2 || titleEn.length < 2 || _lessonBlocks.isEmpty || _lessonBlocks.length > 100) {
      throw Exception('أدخل عنوان الدرس بالعربية والإنجليزية وأضف كتلة محتوى واحدة على الأقل.');
    }
    final contentBlocks = <Map<String, dynamic>>[];
    for (final block in _lessonBlocks) {
      final value = block.content.text.trim();
      final valueEn = block.contentEn.text.trim();
      if (value.isEmpty || (block.type != 'code' && valueEn.isEmpty)) {
        throw Exception('أدخل المحتوى بالعربية والإنجليزية لكل كتلة.');
      }
      if (block.type == 'code') {
        contentBlocks.add({'type': 'code', 'code': value});
      } else {
        contentBlocks.add({
          'type': block.type,
          'text': {'ar': value, 'en': valueEn},
        });
      }
    }
    if (_editingLessonId != null) {
      final lessonIndex = lessons.indexWhere((item) => item is Map &&
          item['id']?.toString() == _editingLessonId);
      if (lessonIndex < 0) throw Exception('الدرس المراد تعديله لم يعد موجوداً في هذه الوحدة.');
      final updated = Map<String, dynamic>.from(lessons[lessonIndex] as Map);
      updated['title'] = {'ar': title, 'en': titleEn};
      updated['contentVersion'] =
          ((updated['contentVersion'] as num?)?.toInt() ?? 1) + 1;
      updated['content'] = {'blocks': contentBlocks};
      lessons[lessonIndex] = updated;
    } else {
      lessons.add({
        'id': 'lesson_' + DateTime.now().microsecondsSinceEpoch.toString(),
        'title': {'ar': title, 'en': titleEn},
        'order': lessons.length * 1000,
        'status': 'draft',
        'contentVersion': 1,
        'content': {'blocks': contentBlocks},
      });
    }
    unit['lessons'] = lessons;
    units[targetUnitIndex] = unit;
    document['units'] = units;
    await _request('PUT',
        '/api/v1/creator/courses/$courseId/levels/$levelId',
        body: {
          'expectedVersion': expectedVersion,
          'levelDocument': document,
        }, accepted: {200});
    _lessonTitle.clear();
    _lessonTitleEn.clear();
    _editingLessonId = null;
    for (final block in _lessonBlocks) {
      block.dispose();
    }
    _lessonBlocks
      ..clear()
      ..add(_CreatorLessonBlockDraft());
    await _loadLevels(courseId);
  });

  bool _isSupportedYouTubeChannelUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.isAbsolute ||
        uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !const {'youtube.com', 'www.youtube.com', 'm.youtube.com'}
            .contains(uri.host.toLowerCase())) {
      return false;
    }

    final path = uri.pathSegments.join('/');
    bool matchesWholePath(String pattern) {
      final match = RegExp(pattern).matchAsPrefix(path);
      return match != null && match.end == path.length;
    }
    return matchesWholePath(r'^@[A-Za-z0-9._-]{3,30}') ||
        matchesWholePath(r'^channel/UC[A-Za-z0-9_-]{22}') ||
        matchesWholePath(r'^(c|user)/[A-Za-z0-9._-]{1,100}');
  }

  Future<void> _linkChannel() => _perform(() async {
    final channelUrl = _channelUrl.text.trim();
    if (!_isSupportedYouTubeChannelUrl(channelUrl)) {
      if (mounted) {
        setState(() => _error =
            'أدخل رابط قناة YouTube صالحاً بصيغة @handle أو /channel/UC… أو /c/… أو /user/… دون رابط فيديو أو قائمة تشغيل.');
      }
      return;
    }
    await _request('POST', '/api/v1/creator/channels/youtube', body: {
      'externalChannelId': _channelId.text.trim(),
      'channelTitle': _channelTitle.text.trim(),
      'channelUrl': channelUrl,
    }, accepted: {201});
    _channelId.clear();
    _channelTitle.clear();
    _channelUrl.clear();
    final result = await _request('GET', '/api/v1/creator/channels');
    if (mounted) {
      setState(() => _channels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _createPlaylist() => _perform(() async {
    final created = await _request('POST', '/api/v1/creator/playlists', body: {
      'title': _playlistTitle.text.trim(),
      'description': _playlistDescription.text.trim(),
      'sourceUrl': _playlistUrl.text.trim(),
    }, accepted: {201});
    _playlistTitle.clear();
    _playlistDescription.clear();
    _playlistUrl.clear();
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() {
        _playlists = (result['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _selectedPlaylistId = created['id']?.toString();
        _playlistItems = [];
      });
    }
  });

  Future<void> _loadPlaylistItems(String playlistId) async {
    final result = await _request(
        'GET', '/api/v1/creator/playlists/$playlistId/items');
    if (mounted) {
      setState(() => _playlistItems = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _addVideo() => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    await _request('POST',
        '/api/v1/creator/playlists/$playlistId/items', body: {
      'videoUrl': _videoUrl.text.trim(),
      'title': _videoTitle.text.trim(),
      'description': _videoDescription.text.trim(),
    }, accepted: {201});
    _videoUrl.clear();
    _videoTitle.clear();
    _videoDescription.clear();
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    final target = index + delta;
    if (target < 0 || target >= _playlistItems.length) return;
    final reordered = List<Map<String, dynamic>>.from(_playlistItems);
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    await _request('PUT',
        '/api/v1/creator/playlists/$playlistId/items/order', body: {
      'itemIds': reordered.map((item) => item['id'].toString()).toList(),
    }, accepted: {204});
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _submitPlaylist(Map<String, dynamic> playlist) =>
      _perform(() async {
    final id = playlist['id'].toString();
    await _request('POST', '/api/v1/creator/playlists/$id/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() => _playlists = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Widget _field(TextEditingController controller, String label,
          {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مساحة المدرس وصانع المحتوى'),
        actions: [
          IconButton(
            tooltip: 'الأرباح وطلبات السحب',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const CreatorEarningsPage(),
            )),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
          IconButton(
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_workspace == null) ...[
            const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
            _field(_educatorName, 'الاسم الذي سيظهر للطلاب'),
            _field(_educatorBio, 'نبذة تعريفية'),
            FilledButton.icon(
              onPressed: _busy ? null : _saveEducatorProfile,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('حفظ الملف التعريفي'),
            ),
            const Divider(height: 28),
            const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
            const SizedBox(height: 12),
            _field(_slug, 'اسم الرابط العام', hint: 'instructor-name'),
            const Text('حدد صفاتك المهنية والتعليمية (يمكن اختيار أكثر من صفة).'),
            ...[
              ('independent_teacher', 'مدرس مستقل'),
              ('professional_trainer', 'مدرب محترف'),
              ('private_tutor', 'مدرس خصوصي'),
              ('university_lecturer', 'محاضر جامعي'),
              ('youtube_educator', 'صانع محتوى تعليمي على YouTube'),
            ].map((option) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(option.$1),
              title: Text(option.$2),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _busy ? null : (selected) {
                setState(() {
                  if (selected == true) {
                    _creatorTypes.add(option.$1);
                  } else {
                    _creatorTypes.remove(option.$1);
                  }
                });
              },
            )),
            FilledButton.icon(
              onPressed: _busy || _creatorTypes.isEmpty ? null : _createWorkspace,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء مساحة المدرس'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(_workspace!['publicSlug']?.toString() ?? 'مساحة صانع المحتوى'),
                subtitle: Text('الحالة: ' + (_workspace!['status']?.toString() ?? '—')),
              ),
            ),
            const SizedBox(height: 20),
            Text('دوراتي التعليمية', style: Theme.of(context).textTheme.titleLarge),
            if (_workspace!['status'] != 'active')
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('يمكنك إنشاء الدورات بعد موافقة الإدارة وتفعيل مساحة المدرس.'),
                ),
              ),
            if (_workspace!['status'] == 'active') ...[
              _field(_courseTitle, 'عنوان الدورة'),
              _field(_courseDescription, 'وصف الدورة'),
              FilledButton.icon(
                onPressed: _busy ? null : _createCourse,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إنشاء دورة تعليمية كمسودة'),
              ),
              if (_courses.isEmpty) const Text('لم تنشئ دورات بعد.'),
              for (final course in _courses)
                Card(
                  child: ListTile(
                    selected: course['id']?.toString() == _selectedCourseId,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(course['title']?.toString() ?? 'دورة تعليمية'),
                    subtitle: Text('الحالة: ' + (course['status']?.toString() ?? 'draft') +
                        ' • الإصدار: ' + (course['version']?.toString() ?? '1')),
                    onTap: _busy ? null : () async {
                      setState(() {
                        _selectedCourseId = course['id'].toString();
                        _loadCourseMetadata(course);
                        _selectedLevelId = null;
                        _selectedUnitId = null;
                        _editingUnitId = null;
                        _editingLessonId = null;
                        _levels = [];
                      });
                      await _loadLevels(course['id'].toString());
                      await _loadAssessments(course['id'].toString());
                    },
                    trailing: course['status'] == 'draft'
                        ? IconButton(
                            tooltip: 'إرسال الدورة للمراجعة',
                            onPressed: _busy ? null : () => _submitCourse(course),
                            icon: const Icon(Icons.send_outlined),
                          )
                        : const Icon(Icons.lock_outline),
                  ),
                ),
              if (_selectedCourseId != null && _courses.any((course) =>
                  course['id'].toString() == _selectedCourseId && course['status'] == 'draft')) ...[
                const Divider(height: 24),
                Text('بيانات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                _field(_editCourseTitleAr, 'اسم الدورة بالعربية'),
                _field(_editCourseTitleEn, 'اسم الدورة بالإنجليزية'),
                _field(_editCourseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 3),
                _field(_editCourseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 3),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _updateCourseMetadata(
                      _courses.firstWhere((item) =>
                          item['id'].toString() == _selectedCourseId)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ بيانات الدورة'),
                ),
                const Divider(height: 24),
                Text('مستويات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_levels.isEmpty) const Text('لم تضف مستويات لهذه الدورة بعد.'),
                for (final level in _levels)
                  ListTile(
                    selected: level['id']?.toString() == _selectedLevelId,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(level['title'] is Map
                        ? (level['title']['ar']?.toString() ?? 'مستوى')
                        : (level['title']?.toString() ?? 'مستوى')),
                    subtitle: Text('الإصدار: ' + (level['version']?.toString() ?? '1')),
                    onTap: () => setState(() {
                      _selectedLevelId = level['id'].toString();
                      _editingUnitId = null;
                      _editingLessonId = null;
                      final units = level['units'] as List? ?? const [];
                      _selectedUnitId = units.isEmpty
                          ? null
                          : (units.first as Map)['id']?.toString();
                    }),
                  ),
                if (_selectedLevelId != null && _levels.any((level) =>
                    level['id'].toString() == _selectedLevelId)) ...[
                  const SizedBox(height: 8),
                  Text('وحدات المستوى المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (var unitIndex = 0;
                      unitIndex < ((_levels.firstWhere((level) =>
                          level['id'].toString() == _selectedLevelId)['units']
                          as List? ?? const []).length);
                      unitIndex++)
                    if ((_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List)[unitIndex] is Map)
                      Builder(builder: (context) {
                        final unit = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List)[unitIndex] as Map;
                        final unitId = unit['id']?.toString() ?? '';
                        final unitCount = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List).length;
                        return ListTile(
                          dense: true,
                          selected: unitId == _selectedUnitId,
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(unit['title'] is Map
                              ? (unit['title']['ar']?.toString() ?? 'وحدة')
                              : 'وحدة'),
                          subtitle: Text('الدروس: ' +
                              ((unit['lessons'] as List?)?.length ?? 0).toString()),
                          onTap: () => setState(() {
                            _selectedUnitId = unitId;
                            _editingLessonId = null;
                            _loadUnitForEdit(Map<String, dynamic>.from(unit));
                          }),
                          trailing: Wrap(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تحريك الوحدة لأعلى',
                                onPressed: _busy || unitIndex == 0
                                    ? null : () => _moveUnit(unitId, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'تحريك الوحدة لأسفل',
                                onPressed: _busy || unitIndex == unitCount - 1
                                    ? null : () => _moveUnit(unitId, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                        );
                      }),
                  if (_selectedUnitId != null) ...[
                    const SizedBox(height: 8),
                    Text('دروس الوحدة المختارة',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final unit in (_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List? ?? const []))
                      if (unit is Map &&
                          unit['id']?.toString() == _selectedUnitId)
                        for (var lessonIndex = 0;
                            lessonIndex < ((unit['lessons'] as List? ?? const []).length);
                            lessonIndex++)
                          if ((unit['lessons'] as List)[lessonIndex] is Map)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.article_outlined),
                              title: Text((unit['lessons'] as List)[lessonIndex]['title'] is Map
                                  ? ((unit['lessons'] as List)[lessonIndex]['title']['ar']?.toString() ?? 'درس')
                                  : ((unit['lessons'] as List)[lessonIndex]['title']?.toString() ?? 'درس')),
                              subtitle: Text('الحالة: ' +
                                  (((unit['lessons'] as List)[lessonIndex]['status'])?.toString() ?? 'draft')),
                              trailing: Wrap(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تحريك لأعلى',
                                    onPressed: _busy || lessonIndex == 0
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'تحريك لأسفل',
                                    onPressed: _busy || lessonIndex == ((unit['lessons'] as List).length - 1)
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  if ((unit['lessons'] as List)[lessonIndex]['status'] == 'draft')
                                    IconButton(
                                      tooltip: 'تعديل الدرس',
                                      onPressed: _busy
                                          ? null
                                          : () => _beginEditLesson(Map<String, dynamic>.from(
                                              (unit['lessons'] as List)[lessonIndex] as Map)),
                                      icon: const Icon(Icons.edit_outlined),
                                    )
                                  else
                                    const Icon(Icons.lock_outline),
                                ],
                              ),
                            ),
                  ],
                  _field(_unitTitle, 'عنوان الوحدة الجديدة بالعربية'),
                  _field(_unitTitleEn, 'عنوان الوحدة الجديدة بالإنجليزية'),
                  if (_editingUnitId != null) ...[
                    _field(_editUnitTitleAr, 'عنوان الوحدة بالعربية'),
                    _field(_editUnitTitleEn, 'عنوان الوحدة بالإنجليزية'),
                    FilledButton.icon(
                      onPressed: _busy ? null : _updateUnitTitle,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ عنوان الوحدة'),
                    ),
                  ],

                  FilledButton.icon(
                    onPressed: _busy ? null : _createUnit,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('إضافة وحدة إلى المستوى'),
                  ),
                ],
                _field(_levelTitle, 'عنوان المستوى الجديد'),
                FilledButton.icon(
                  onPressed: _busy ? null : _createLevel,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة مستوى أولي'),
                ),
                const Divider(height: 28),
                Text('اختبارات الدورة',style:Theme.of(context).textTheme.titleMedium),
                if(_assessments.isEmpty)const Text('لا توجد اختبارات لهذه الدورة بعد.'),
                for(final assessment in _assessments)
                  ListTile(
                    leading:const Icon(Icons.quiz_outlined),
                    title:Text(assessment['title'] is Map
                      ? (assessment['title']['ar']?.toString()??'اختبار')
                      : (assessment['title']?.toString()??'اختبار')),
                    subtitle:Text('الأسئلة: '+((assessment['questions'] as List? ?? const []).length).toString()+
                      ' • الحالة: '+(assessment['status']?.toString()??'draft')),
                  ),
                _field(_assessmentTitle,'عنوان الاختبار'),
                for(var questionIndex=0;questionIndex<_questionDrafts.length;questionIndex++)
                  Card(child:Padding(
                    padding:const EdgeInsets.all(12),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[
                        Expanded(child:Text('السؤال '+(questionIndex+1).toString(),
                          style:Theme.of(context).textTheme.titleSmall)),
                        if(_questionDrafts.length>1)IconButton(
                          tooltip:'حذف السؤال',
                          onPressed:_busy?null:()=>_removeQuestionDraft(questionIndex),
                          icon:const Icon(Icons.delete_outline)),
                      ]),
                      _field(_questionDrafts[questionIndex].prompt,'نص السؤال'),
                      DropdownButtonFormField<String>(
                        value:_questionDrafts[questionIndex].type,
                        decoration:const InputDecoration(labelText:'نوع السؤال'),
                        items:const [
                          DropdownMenuItem(value:'single_choice',child:Text('اختيار واحد')),
                          DropdownMenuItem(value:'multiple_choice',child:Text('اختيارات متعددة')),
                          DropdownMenuItem(value:'short_answer',child:Text('إجابة قصيرة')),
                        ],
                        onChanged:_busy?null:(value)=>setState(()=>
                          _questionDrafts[questionIndex].type=value??'single_choice'),
                      ),
                      const SizedBox(height:8),
                      _field(_questionDrafts[questionIndex].points,'الدرجة'),
                      if(_questionDrafts[questionIndex].type=='short_answer')...[
                        _field(_questionDrafts[questionIndex].correctAnswers,'الإجابات الصحيحة المقبولة (كل إجابة بسطر)',maxLines:3),
                      ]else...[
                        _field(_questionDrafts[questionIndex].options,'الخيارات (كل خيار بسطر)',maxLines:4),
                        _field(_questionDrafts[questionIndex].correctAnswers,
                          _questionDrafts[questionIndex].type=='single_choice'
                            ? 'رقم الخيار الصحيح' : 'أرقام الخيارات الصحيحة مفصولة بفواصل'),
                      ],
                    ]),
                  )),
                OutlinedButton.icon(onPressed:_busy?null:_addQuestionDraft,
                  icon:const Icon(Icons.add),label:const Text('إضافة سؤال')),
                FilledButton.icon(onPressed:_busy?null:_createAssessment,
                  icon:const Icon(Icons.save_outlined),label:const Text('حفظ الاختبار كمسودة')),
                if (_selectedLevelId != null) ...[
                  const Divider(height: 24),
                  Text(_editingLessonId == null ? 'إضافة درس إلى الوحدة' : 'تعديل الدرس المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  _field(_lessonTitle, 'عنوان الدرس بالعربية'),
                  _field(_lessonTitleEn, 'عنوان الدرس بالإنجليزية'),
                  for (var blockIndex = 0;
                      blockIndex < _lessonBlocks.length;
                      blockIndex++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('كتلة المحتوى ' +
                                    (blockIndex + 1).toString())),
                                if (_lessonBlocks.length > 1)
                                  IconButton(
                                    tooltip: 'حذف الكتلة',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeLessonBlock(blockIndex),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              value: _lessonBlocks[blockIndex].type,
                              decoration: const InputDecoration(
                                  labelText: 'نوع المحتوى'),
                              items: const [
                                DropdownMenuItem(value: 'text', child: Text('نص')),
                                DropdownMenuItem(value: 'heading', child: Text('عنوان فرعي')),
                                DropdownMenuItem(value: 'quote', child: Text('اقتباس')),
                                DropdownMenuItem(value: 'callout', child: Text('ملاحظة')),
                                DropdownMenuItem(value: 'code', child: Text('كتلة برمجية')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() =>
                                      _lessonBlocks[blockIndex].type =
                                          value ?? 'text'),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              _lessonBlocks[blockIndex].content,
                              _lessonBlocks[blockIndex].type == 'code'
                                  ? 'محتوى الكود'
                                  : 'النص بالعربية',
                              maxLines: _lessonBlocks[blockIndex].type == 'code'
                                  ? 8
                                  : 4,
                            ),
                            if (_lessonBlocks[blockIndex].type != 'code')
                              _field(
                                _lessonBlocks[blockIndex].contentEn,
                                'النص بالإنجليزية',
                                maxLines: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _lessonBlocks.length >= 100
                        ? null
                        : _addLessonBlock,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة كتلة محتوى'),
                  ),
                  Row(children: [
                    Expanded(child: FilledButton.icon(
                      onPressed: _busy ? null : _createLesson,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_editingLessonId == null ? 'حفظ الدرس كمسودة' : 'حفظ تعديلات الدرس'),
                    )),
                    if (_editingLessonId != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelEditLesson,
                        child: const Text('إلغاء'),
                      ),
                    ],
                  ]),
                ],
              ],
            ],
            const Divider(height: 32),
            Text('قنوات YouTube المرتبطة',
                style: Theme.of(context).textTheme.titleLarge),
            if (_channels.isEmpty) const Text('لم تربط قناة بعد.'),
            for (final channel in _channels)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: Text(channel['channelTitle']?.toString() ?? 'قناة YouTube'),
                  subtitle: Text(
                    (channel['channelUrl']?.toString() ?? '') +
                    ' • حالة التحقق: ' +
                    (channel['verificationStatus']?.toString() ?? 'pending'),
                  ),
                ),
              ),
            _field(_channelTitle, 'اسم القناة'),
            _field(_channelId, 'معرّف القناة على YouTube'),
            _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@yourchannel'),
            FilledButton.icon(
              onPressed: _busy ? null : _linkChannel,
              icon: const Icon(Icons.link),
              label: const Text('ربط قناة YouTube'),
            ),
            const Divider(height: 32),
            Text('قوائم الدروس التعليمية',
                style: Theme.of(context).textTheme.titleLarge),
            _field(_playlistTitle, 'عنوان قائمة الدروس'),
            _field(_playlistDescription, 'وصف القائمة'),
            _field(_playlistUrl, 'رابط قائمة YouTube',
                hint: 'https://www.youtube.com/playlist?list=...'),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlaylist,
              icon: const Icon(Icons.playlist_add),
              label: const Text('إضافة قائمة دروس'),
            ),
            if (_playlists.isEmpty) const Text('لم تضف أي قائمة بعد.'),
            for (final playlist in _playlists)
              Card(
                child: ListTile(
                  selected: playlist['id']?.toString() == _selectedPlaylistId,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(playlist['title']?.toString() ?? 'قائمة تعليمية'),
                  subtitle: Text((playlist['status']?.toString() ?? 'draft') +
                      ' • ' + (playlist['verificationStatus']?.toString() ?? 'unverified')),
                  onTap: _busy ? null : () async {
                    setState(() => _selectedPlaylistId = playlist['id'].toString());
                    await _loadPlaylistItems(playlist['id'].toString());
                  },
                  trailing: playlist['status'] == 'draft'
                      ? IconButton(
                          tooltip: 'إرسال للمراجعة',
                          onPressed: _busy ? null : () => _submitPlaylist(playlist),
                          icon: const Icon(Icons.send_outlined),
                        )
                      : const Icon(Icons.lock_outline),
                ),
              ),
            if (_selectedPlaylistId != null) ...[
              const Divider(height: 32),
              Text('محتوى القائمة المختارة',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_playlistItems.isEmpty)
                const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
              for (var index = 0; index < _playlistItems.length; index++)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(_playlistItems[index]['title']?.toString() ?? 'درس فيديو'),
                  subtitle: Text(_playlistItems[index]['canonicalUrl']?.toString() ?? ''),
                  trailing: Wrap(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        onPressed: _busy || index == 0 ? null : () => _moveItem(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        onPressed: _busy || index == _playlistItems.length - 1
                            ? null : () => _moveItem(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                  onTap: () {
                    final uri = Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString() ?? '');
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
              _field(_videoTitle, 'عنوان الفيديو'),
              _field(_videoUrl, 'رابط فيديو YouTube'),
              _field(_videoDescription, 'وصف الفيديو'),
              FilledButton.icon(
                onPressed: _busy ? null : _addVideo,
                icon: const Icon(Icons.add_link),
                label: const Text('إضافة فيديو إلى القائمة'),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}

class AcademyWorkspacePage extends StatelessWidget {
  const AcademyWorkspacePage({required this.memberships, super.key});

  final List<Map<String, dynamic>> memberships;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مساحة عمل الأكاديميات')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final membership in memberships)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_outlined),
                    title: Text(membership['academyId'].toString()),
                    subtitle: Text('${membership['role']} • ${membership['status']}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: membership['status'] != 'active' ? null : () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AcademyCoursesPage(
                            academyId: membership['academyId'].toString(),
                            role: membership['role'].toString(),
                          ),
                        )),
                  ),
                ),
            ],
          ),
        ),
      );
}

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, required this.role, super.key});
  final String academyId;
  final String role;

  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  late Future<Catalogue> _catalogue;
  late Future<List<Map<String, dynamic>>> _members;
  final _memberEmail = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  String _memberRole = 'student';
  bool _savingMember = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _catalogue = _loadCatalogue();
    _members = widget.role == 'academy_admin' ? _loadMembers() : Future.value(<Map<String, dynamic>>[]);
  }

  Future<List<Map<String, dynamic>>> _loadMembers() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل أعضاء الأكاديمية');
    return (jsonDecode(response.body) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @override
  void dispose() {
    _memberEmail.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    super.dispose();
  }

  Future<Catalogue> _loadCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/academies/${widget.academyId}/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل مناهج الأكاديمية (HTTP ${response.statusCode})');
    return Catalogue.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }



  Future<void> _createAcademyCourse(String stage) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final id = _courseId.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'schemaVersion': '1.0.0',
          'documentType': 'course',
          'id': id,
          'slug': id.toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'academic': {
            'stage': stage,
            'gradeOrYear': null,
            'subjectId': id,
            'specialtyId': null,
            'qualificationLevel': null,
            'jurisdiction': null,
          },
          'delivery': {'mode': 'self_paced', 'liveProvider': null},
          'language': 'ar',
          'supportedLanguages': ['ar', 'en'],
          'levelRefs': [],
          'assessments': [],
          'instructorIds': [],
          'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء الدورة');
      if (mounted) setState(() {
        _message = 'تم إنشاء الدورة كمسودة خاصة';
        _catalogue = _loadCatalogue();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  Future<void> _setMemberStatus(Map<String, dynamic> member, String status) async {
    if (status == 'suspended') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأكيد تعليق العضوية'),
            content: Text('سيُمنع ${member['email']} من استخدام مساحة الأكاديمية. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تعليق العضوية')),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': member['email'],
          'role': member['role'],
          'status': status,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تعليق آخر مدير نشط أو تغيير دوره. عيّن مديراً نشطاً آخر أولاً.'
            : 'تعذر تحديث حالة العضوية');
      }
      if (mounted) setState(() {
        _message = status == 'active'
            ? 'تم تفعيل عضوية ${member['email']}'
            : 'تم تعليق عضوية ${member['email']}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addMember() async {
    if (_savingMember) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': _memberEmail.text.trim(),
          'role': _memberRole,
          'status': 'active',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تغيير دور آخر مدير نشط. عيّن مديراً نشطاً آخر أولاً.'
            : body is Map ? body['code'] ?? body['title'] : 'تعذر إضافة العضو');
      }
      if (mounted) setState(() {
        _message = 'تم إسناد دور $_memberRole إلى ${_memberEmail.text.trim()}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text('أكاديمية ${widget.academyId}')),
          body: FutureBuilder<Catalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final courses = snapshot.data!.courses;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.role == 'instructor'
                        ? 'الدورات المكلّف بها: ${courses.length}'
                        : 'الدورات والمناهج: ${courses.length}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final course in courses)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                        subtitle: Text('${course['status']} • ${course['reviewStatus']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseDetailPage(
                            academyId: widget.academyId,
                            courseId: course['id'].toString(),
                          ),
                        )),
                      ),
                    ),


                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('إضافة دورة جديدة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _courseId, decoration: const InputDecoration(labelText: 'معرّف الدورة', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleAr, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleEn, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : () {
                        final academy = snapshot.data!.academies.firstWhere(
                          (item) => item['id'] == widget.academyId,
                          orElse: () => {'stage': 'professional'},
                        );
                        _createAcademyCourse(academy['stage']?.toString() ?? 'professional');
                      },
                      child: const Text('إنشاء الدورة كمسودة'),
                    ),
                  ],
                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('أعضاء الأكاديمية وطلبات الانضمام', style: Theme.of(context).textTheme.titleLarge),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _members,
                      builder: (context, memberSnapshot) {
                        if (memberSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (memberSnapshot.hasError) return Text(memberSnapshot.error.toString());
                        final members = memberSnapshot.data!;
                        return Column(
                          children: [
                            for (final member in members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(member['status'] == 'pending' ? Icons.pending_outlined : Icons.person_outline),
                                title: Text(member['email'].toString()),
                                subtitle: Text('${member['role']} • ${member['status']}'),
                                trailing: member['status'] == 'pending'
                                    ? IconButton(
                                        tooltip: 'الموافقة على الانضمام',
                                        icon: const Icon(Icons.check_circle_outline),
                                        onPressed: () => _setMemberStatus(member, 'active'),
                                      )
                                    : member['role'] == 'academy_admin'
                                        ? null
                                        : IconButton(
                                            tooltip: member['status'] == 'suspended'
                                                ? 'إعادة تفعيل العضوية'
                                                : 'تعليق العضوية',
                                            icon: Icon(member['status'] == 'suspended'
                                                ? Icons.play_circle_outline
                                                : Icons.pause_circle_outline),
                                            onPressed: () => _setMemberStatus(
                                              member,
                                              member['status'] == 'suspended' ? 'active' : 'suspended',
                                            ),
                                          ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() => _members = _loadMembers()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('تحديث الأعضاء'),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('إسناد طالب أو مدرب', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _memberEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب الموجود', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _memberRole,
                      decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                      items: const [
                        DropdownMenuItem(value: 'student', child: Text('طالب')),
                        DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                      ],
                      onChanged: _savingMember ? null : (value) => setState(() => _memberRole = value ?? 'student'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : _addMember,
                      child: _savingMember ? const CircularProgressIndicator() : const Text('إسناد العضوية'),
                    ),
                    if (_message != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_message!),
                    ),
  
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    final reference = _providerReference.text.trim();
    if (status == 'paid' && reference.isEmpty) {
      setState(() => _error = 'أدخل مرجع التحويل الصادر عن مزود الدفع قبل تأكيد الدفع.');
      return;
    }
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'هذه الطلبات لا تعني أن الأموال حُوّلت. لا تؤكد حالة «مدفوع» إلا بعد تنفيذ التحويل فعلياً خارج المنصة والتحقق من مرجع المزود.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع التحويل لدى المزود (مطلوب عند تأكيد الدفع)'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing')
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'paid'),
                            child: const Text('تأكيد التحويل كمدفوع'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'شهادات صادرة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => CourseDetailPage(
                                  academyId: item['academyId'].toString(),
                                  courseId: item['courseId'].toString(),
                                ),
                              )),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('متابعة التعلم'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

).hasMatch(path) ||
        RegExp(r'^channel/UC[A-Za-z0-9_-]{22}
    _channelId.clear();
    _channelTitle.clear();
    _channelUrl.clear();
    final result = await _request('GET', '/api/v1/creator/channels');
    if (mounted) {
      setState(() => _channels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _createPlaylist() => _perform(() async {
    final created = await _request('POST', '/api/v1/creator/playlists', body: {
      'title': _playlistTitle.text.trim(),
      'description': _playlistDescription.text.trim(),
      'sourceUrl': _playlistUrl.text.trim(),
    }, accepted: {201});
    _playlistTitle.clear();
    _playlistDescription.clear();
    _playlistUrl.clear();
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() {
        _playlists = (result['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _selectedPlaylistId = created['id']?.toString();
        _playlistItems = [];
      });
    }
  });

  Future<void> _loadPlaylistItems(String playlistId) async {
    final result = await _request(
        'GET', '/api/v1/creator/playlists/$playlistId/items');
    if (mounted) {
      setState(() => _playlistItems = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _addVideo() => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    await _request('POST',
        '/api/v1/creator/playlists/$playlistId/items', body: {
      'videoUrl': _videoUrl.text.trim(),
      'title': _videoTitle.text.trim(),
      'description': _videoDescription.text.trim(),
    }, accepted: {201});
    _videoUrl.clear();
    _videoTitle.clear();
    _videoDescription.clear();
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    final target = index + delta;
    if (target < 0 || target >= _playlistItems.length) return;
    final reordered = List<Map<String, dynamic>>.from(_playlistItems);
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    await _request('PUT',
        '/api/v1/creator/playlists/$playlistId/items/order', body: {
      'itemIds': reordered.map((item) => item['id'].toString()).toList(),
    }, accepted: {204});
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _submitPlaylist(Map<String, dynamic> playlist) =>
      _perform(() async {
    final id = playlist['id'].toString();
    await _request('POST', '/api/v1/creator/playlists/$id/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() => _playlists = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Widget _field(TextEditingController controller, String label,
          {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مساحة المدرس وصانع المحتوى'),
        actions: [
          IconButton(
            tooltip: 'الأرباح وطلبات السحب',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const CreatorEarningsPage(),
            )),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
          IconButton(
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_workspace == null) ...[
            const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
            _field(_educatorName, 'الاسم الذي سيظهر للطلاب'),
            _field(_educatorBio, 'نبذة تعريفية'),
            FilledButton.icon(
              onPressed: _busy ? null : _saveEducatorProfile,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('حفظ الملف التعريفي'),
            ),
            const Divider(height: 28),
            const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
            const SizedBox(height: 12),
            _field(_slug, 'اسم الرابط العام', hint: 'instructor-name'),
            const Text('حدد صفاتك المهنية والتعليمية (يمكن اختيار أكثر من صفة).'),
            ...[
              ('independent_teacher', 'مدرس مستقل'),
              ('professional_trainer', 'مدرب محترف'),
              ('private_tutor', 'مدرس خصوصي'),
              ('university_lecturer', 'محاضر جامعي'),
              ('youtube_educator', 'صانع محتوى تعليمي على YouTube'),
            ].map((option) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(option.$1),
              title: Text(option.$2),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _busy ? null : (selected) {
                setState(() {
                  if (selected == true) {
                    _creatorTypes.add(option.$1);
                  } else {
                    _creatorTypes.remove(option.$1);
                  }
                });
              },
            )),
            FilledButton.icon(
              onPressed: _busy || _creatorTypes.isEmpty ? null : _createWorkspace,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء مساحة المدرس'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(_workspace!['publicSlug']?.toString() ?? 'مساحة صانع المحتوى'),
                subtitle: Text('الحالة: ' + (_workspace!['status']?.toString() ?? '—')),
              ),
            ),
            const SizedBox(height: 20),
            Text('دوراتي التعليمية', style: Theme.of(context).textTheme.titleLarge),
            if (_workspace!['status'] != 'active')
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('يمكنك إنشاء الدورات بعد موافقة الإدارة وتفعيل مساحة المدرس.'),
                ),
              ),
            if (_workspace!['status'] == 'active') ...[
              _field(_courseTitle, 'عنوان الدورة'),
              _field(_courseDescription, 'وصف الدورة'),
              FilledButton.icon(
                onPressed: _busy ? null : _createCourse,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إنشاء دورة تعليمية كمسودة'),
              ),
              if (_courses.isEmpty) const Text('لم تنشئ دورات بعد.'),
              for (final course in _courses)
                Card(
                  child: ListTile(
                    selected: course['id']?.toString() == _selectedCourseId,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(course['title']?.toString() ?? 'دورة تعليمية'),
                    subtitle: Text('الحالة: ' + (course['status']?.toString() ?? 'draft') +
                        ' • الإصدار: ' + (course['version']?.toString() ?? '1')),
                    onTap: _busy ? null : () async {
                      setState(() {
                        _selectedCourseId = course['id'].toString();
                        _loadCourseMetadata(course);
                        _selectedLevelId = null;
                        _selectedUnitId = null;
                        _editingUnitId = null;
                        _editingLessonId = null;
                        _levels = [];
                      });
                      await _loadLevels(course['id'].toString());
                      await _loadAssessments(course['id'].toString());
                    },
                    trailing: course['status'] == 'draft'
                        ? IconButton(
                            tooltip: 'إرسال الدورة للمراجعة',
                            onPressed: _busy ? null : () => _submitCourse(course),
                            icon: const Icon(Icons.send_outlined),
                          )
                        : const Icon(Icons.lock_outline),
                  ),
                ),
              if (_selectedCourseId != null && _courses.any((course) =>
                  course['id'].toString() == _selectedCourseId && course['status'] == 'draft')) ...[
                const Divider(height: 24),
                Text('بيانات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                _field(_editCourseTitleAr, 'اسم الدورة بالعربية'),
                _field(_editCourseTitleEn, 'اسم الدورة بالإنجليزية'),
                _field(_editCourseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 3),
                _field(_editCourseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 3),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _updateCourseMetadata(
                      _courses.firstWhere((item) =>
                          item['id'].toString() == _selectedCourseId)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ بيانات الدورة'),
                ),
                const Divider(height: 24),
                Text('مستويات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_levels.isEmpty) const Text('لم تضف مستويات لهذه الدورة بعد.'),
                for (final level in _levels)
                  ListTile(
                    selected: level['id']?.toString() == _selectedLevelId,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(level['title'] is Map
                        ? (level['title']['ar']?.toString() ?? 'مستوى')
                        : (level['title']?.toString() ?? 'مستوى')),
                    subtitle: Text('الإصدار: ' + (level['version']?.toString() ?? '1')),
                    onTap: () => setState(() {
                      _selectedLevelId = level['id'].toString();
                      _editingUnitId = null;
                      _editingLessonId = null;
                      final units = level['units'] as List? ?? const [];
                      _selectedUnitId = units.isEmpty
                          ? null
                          : (units.first as Map)['id']?.toString();
                    }),
                  ),
                if (_selectedLevelId != null && _levels.any((level) =>
                    level['id'].toString() == _selectedLevelId)) ...[
                  const SizedBox(height: 8),
                  Text('وحدات المستوى المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (var unitIndex = 0;
                      unitIndex < ((_levels.firstWhere((level) =>
                          level['id'].toString() == _selectedLevelId)['units']
                          as List? ?? const []).length);
                      unitIndex++)
                    if ((_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List)[unitIndex] is Map)
                      Builder(builder: (context) {
                        final unit = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List)[unitIndex] as Map;
                        final unitId = unit['id']?.toString() ?? '';
                        final unitCount = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List).length;
                        return ListTile(
                          dense: true,
                          selected: unitId == _selectedUnitId,
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(unit['title'] is Map
                              ? (unit['title']['ar']?.toString() ?? 'وحدة')
                              : 'وحدة'),
                          subtitle: Text('الدروس: ' +
                              ((unit['lessons'] as List?)?.length ?? 0).toString()),
                          onTap: () => setState(() {
                            _selectedUnitId = unitId;
                            _editingLessonId = null;
                            _loadUnitForEdit(Map<String, dynamic>.from(unit));
                          }),
                          trailing: Wrap(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تحريك الوحدة لأعلى',
                                onPressed: _busy || unitIndex == 0
                                    ? null : () => _moveUnit(unitId, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'تحريك الوحدة لأسفل',
                                onPressed: _busy || unitIndex == unitCount - 1
                                    ? null : () => _moveUnit(unitId, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                        );
                      }),
                  if (_selectedUnitId != null) ...[
                    const SizedBox(height: 8),
                    Text('دروس الوحدة المختارة',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final unit in (_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List? ?? const []))
                      if (unit is Map &&
                          unit['id']?.toString() == _selectedUnitId)
                        for (var lessonIndex = 0;
                            lessonIndex < ((unit['lessons'] as List? ?? const []).length);
                            lessonIndex++)
                          if ((unit['lessons'] as List)[lessonIndex] is Map)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.article_outlined),
                              title: Text((unit['lessons'] as List)[lessonIndex]['title'] is Map
                                  ? ((unit['lessons'] as List)[lessonIndex]['title']['ar']?.toString() ?? 'درس')
                                  : ((unit['lessons'] as List)[lessonIndex]['title']?.toString() ?? 'درس')),
                              subtitle: Text('الحالة: ' +
                                  (((unit['lessons'] as List)[lessonIndex]['status'])?.toString() ?? 'draft')),
                              trailing: Wrap(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تحريك لأعلى',
                                    onPressed: _busy || lessonIndex == 0
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'تحريك لأسفل',
                                    onPressed: _busy || lessonIndex == ((unit['lessons'] as List).length - 1)
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  if ((unit['lessons'] as List)[lessonIndex]['status'] == 'draft')
                                    IconButton(
                                      tooltip: 'تعديل الدرس',
                                      onPressed: _busy
                                          ? null
                                          : () => _beginEditLesson(Map<String, dynamic>.from(
                                              (unit['lessons'] as List)[lessonIndex] as Map)),
                                      icon: const Icon(Icons.edit_outlined),
                                    )
                                  else
                                    const Icon(Icons.lock_outline),
                                ],
                              ),
                            ),
                  ],
                  _field(_unitTitle, 'عنوان الوحدة الجديدة بالعربية'),
                  _field(_unitTitleEn, 'عنوان الوحدة الجديدة بالإنجليزية'),
                  if (_editingUnitId != null) ...[
                    _field(_editUnitTitleAr, 'عنوان الوحدة بالعربية'),
                    _field(_editUnitTitleEn, 'عنوان الوحدة بالإنجليزية'),
                    FilledButton.icon(
                      onPressed: _busy ? null : _updateUnitTitle,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ عنوان الوحدة'),
                    ),
                  ],

                  FilledButton.icon(
                    onPressed: _busy ? null : _createUnit,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('إضافة وحدة إلى المستوى'),
                  ),
                ],
                _field(_levelTitle, 'عنوان المستوى الجديد'),
                FilledButton.icon(
                  onPressed: _busy ? null : _createLevel,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة مستوى أولي'),
                ),
                const Divider(height: 28),
                Text('اختبارات الدورة',style:Theme.of(context).textTheme.titleMedium),
                if(_assessments.isEmpty)const Text('لا توجد اختبارات لهذه الدورة بعد.'),
                for(final assessment in _assessments)
                  ListTile(
                    leading:const Icon(Icons.quiz_outlined),
                    title:Text(assessment['title'] is Map
                      ? (assessment['title']['ar']?.toString()??'اختبار')
                      : (assessment['title']?.toString()??'اختبار')),
                    subtitle:Text('الأسئلة: '+((assessment['questions'] as List? ?? const []).length).toString()+
                      ' • الحالة: '+(assessment['status']?.toString()??'draft')),
                  ),
                _field(_assessmentTitle,'عنوان الاختبار'),
                for(var questionIndex=0;questionIndex<_questionDrafts.length;questionIndex++)
                  Card(child:Padding(
                    padding:const EdgeInsets.all(12),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[
                        Expanded(child:Text('السؤال '+(questionIndex+1).toString(),
                          style:Theme.of(context).textTheme.titleSmall)),
                        if(_questionDrafts.length>1)IconButton(
                          tooltip:'حذف السؤال',
                          onPressed:_busy?null:()=>_removeQuestionDraft(questionIndex),
                          icon:const Icon(Icons.delete_outline)),
                      ]),
                      _field(_questionDrafts[questionIndex].prompt,'نص السؤال'),
                      DropdownButtonFormField<String>(
                        value:_questionDrafts[questionIndex].type,
                        decoration:const InputDecoration(labelText:'نوع السؤال'),
                        items:const [
                          DropdownMenuItem(value:'single_choice',child:Text('اختيار واحد')),
                          DropdownMenuItem(value:'multiple_choice',child:Text('اختيارات متعددة')),
                          DropdownMenuItem(value:'short_answer',child:Text('إجابة قصيرة')),
                        ],
                        onChanged:_busy?null:(value)=>setState(()=>
                          _questionDrafts[questionIndex].type=value??'single_choice'),
                      ),
                      const SizedBox(height:8),
                      _field(_questionDrafts[questionIndex].points,'الدرجة'),
                      if(_questionDrafts[questionIndex].type=='short_answer')...[
                        _field(_questionDrafts[questionIndex].correctAnswers,'الإجابات الصحيحة المقبولة (كل إجابة بسطر)',maxLines:3),
                      ]else...[
                        _field(_questionDrafts[questionIndex].options,'الخيارات (كل خيار بسطر)',maxLines:4),
                        _field(_questionDrafts[questionIndex].correctAnswers,
                          _questionDrafts[questionIndex].type=='single_choice'
                            ? 'رقم الخيار الصحيح' : 'أرقام الخيارات الصحيحة مفصولة بفواصل'),
                      ],
                    ]),
                  )),
                OutlinedButton.icon(onPressed:_busy?null:_addQuestionDraft,
                  icon:const Icon(Icons.add),label:const Text('إضافة سؤال')),
                FilledButton.icon(onPressed:_busy?null:_createAssessment,
                  icon:const Icon(Icons.save_outlined),label:const Text('حفظ الاختبار كمسودة')),
                if (_selectedLevelId != null) ...[
                  const Divider(height: 24),
                  Text(_editingLessonId == null ? 'إضافة درس إلى الوحدة' : 'تعديل الدرس المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  _field(_lessonTitle, 'عنوان الدرس بالعربية'),
                  _field(_lessonTitleEn, 'عنوان الدرس بالإنجليزية'),
                  for (var blockIndex = 0;
                      blockIndex < _lessonBlocks.length;
                      blockIndex++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('كتلة المحتوى ' +
                                    (blockIndex + 1).toString())),
                                if (_lessonBlocks.length > 1)
                                  IconButton(
                                    tooltip: 'حذف الكتلة',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeLessonBlock(blockIndex),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              value: _lessonBlocks[blockIndex].type,
                              decoration: const InputDecoration(
                                  labelText: 'نوع المحتوى'),
                              items: const [
                                DropdownMenuItem(value: 'text', child: Text('نص')),
                                DropdownMenuItem(value: 'heading', child: Text('عنوان فرعي')),
                                DropdownMenuItem(value: 'quote', child: Text('اقتباس')),
                                DropdownMenuItem(value: 'callout', child: Text('ملاحظة')),
                                DropdownMenuItem(value: 'code', child: Text('كتلة برمجية')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() =>
                                      _lessonBlocks[blockIndex].type =
                                          value ?? 'text'),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              _lessonBlocks[blockIndex].content,
                              _lessonBlocks[blockIndex].type == 'code'
                                  ? 'محتوى الكود'
                                  : 'النص بالعربية',
                              maxLines: _lessonBlocks[blockIndex].type == 'code'
                                  ? 8
                                  : 4,
                            ),
                            if (_lessonBlocks[blockIndex].type != 'code')
                              _field(
                                _lessonBlocks[blockIndex].contentEn,
                                'النص بالإنجليزية',
                                maxLines: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _lessonBlocks.length >= 100
                        ? null
                        : _addLessonBlock,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة كتلة محتوى'),
                  ),
                  Row(children: [
                    Expanded(child: FilledButton.icon(
                      onPressed: _busy ? null : _createLesson,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_editingLessonId == null ? 'حفظ الدرس كمسودة' : 'حفظ تعديلات الدرس'),
                    )),
                    if (_editingLessonId != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelEditLesson,
                        child: const Text('إلغاء'),
                      ),
                    ],
                  ]),
                ],
              ],
            ],
            const Divider(height: 32),
            Text('قنوات YouTube المرتبطة',
                style: Theme.of(context).textTheme.titleLarge),
            if (_channels.isEmpty) const Text('لم تربط قناة بعد.'),
            for (final channel in _channels)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: Text(channel['channelTitle']?.toString() ?? 'قناة YouTube'),
                  subtitle: Text(
                    (channel['channelUrl']?.toString() ?? '') +
                    ' • حالة التحقق: ' +
                    (channel['verificationStatus']?.toString() ?? 'pending'),
                  ),
                ),
              ),
            _field(_channelTitle, 'اسم القناة'),
            _field(_channelId, 'معرّف القناة على YouTube'),
            _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@yourchannel'),
            FilledButton.icon(
              onPressed: _busy ? null : _linkChannel,
              icon: const Icon(Icons.link),
              label: const Text('ربط قناة YouTube'),
            ),
            const Divider(height: 32),
            Text('قوائم الدروس التعليمية',
                style: Theme.of(context).textTheme.titleLarge),
            _field(_playlistTitle, 'عنوان قائمة الدروس'),
            _field(_playlistDescription, 'وصف القائمة'),
            _field(_playlistUrl, 'رابط قائمة YouTube',
                hint: 'https://www.youtube.com/playlist?list=...'),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlaylist,
              icon: const Icon(Icons.playlist_add),
              label: const Text('إضافة قائمة دروس'),
            ),
            if (_playlists.isEmpty) const Text('لم تضف أي قائمة بعد.'),
            for (final playlist in _playlists)
              Card(
                child: ListTile(
                  selected: playlist['id']?.toString() == _selectedPlaylistId,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(playlist['title']?.toString() ?? 'قائمة تعليمية'),
                  subtitle: Text((playlist['status']?.toString() ?? 'draft') +
                      ' • ' + (playlist['verificationStatus']?.toString() ?? 'unverified')),
                  onTap: _busy ? null : () async {
                    setState(() => _selectedPlaylistId = playlist['id'].toString());
                    await _loadPlaylistItems(playlist['id'].toString());
                  },
                  trailing: playlist['status'] == 'draft'
                      ? IconButton(
                          tooltip: 'إرسال للمراجعة',
                          onPressed: _busy ? null : () => _submitPlaylist(playlist),
                          icon: const Icon(Icons.send_outlined),
                        )
                      : const Icon(Icons.lock_outline),
                ),
              ),
            if (_selectedPlaylistId != null) ...[
              const Divider(height: 32),
              Text('محتوى القائمة المختارة',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_playlistItems.isEmpty)
                const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
              for (var index = 0; index < _playlistItems.length; index++)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(_playlistItems[index]['title']?.toString() ?? 'درس فيديو'),
                  subtitle: Text(_playlistItems[index]['canonicalUrl']?.toString() ?? ''),
                  trailing: Wrap(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        onPressed: _busy || index == 0 ? null : () => _moveItem(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        onPressed: _busy || index == _playlistItems.length - 1
                            ? null : () => _moveItem(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                  onTap: () {
                    final uri = Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString() ?? '');
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
              _field(_videoTitle, 'عنوان الفيديو'),
              _field(_videoUrl, 'رابط فيديو YouTube'),
              _field(_videoDescription, 'وصف الفيديو'),
              FilledButton.icon(
                onPressed: _busy ? null : _addVideo,
                icon: const Icon(Icons.add_link),
                label: const Text('إضافة فيديو إلى القائمة'),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}

class AcademyWorkspacePage extends StatelessWidget {
  const AcademyWorkspacePage({required this.memberships, super.key});

  final List<Map<String, dynamic>> memberships;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مساحة عمل الأكاديميات')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final membership in memberships)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_outlined),
                    title: Text(membership['academyId'].toString()),
                    subtitle: Text('${membership['role']} • ${membership['status']}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: membership['status'] != 'active' ? null : () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AcademyCoursesPage(
                            academyId: membership['academyId'].toString(),
                            role: membership['role'].toString(),
                          ),
                        )),
                  ),
                ),
            ],
          ),
        ),
      );
}

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, required this.role, super.key});
  final String academyId;
  final String role;

  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  late Future<Catalogue> _catalogue;
  late Future<List<Map<String, dynamic>>> _members;
  final _memberEmail = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  String _memberRole = 'student';
  bool _savingMember = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _catalogue = _loadCatalogue();
    _members = widget.role == 'academy_admin' ? _loadMembers() : Future.value(<Map<String, dynamic>>[]);
  }

  Future<List<Map<String, dynamic>>> _loadMembers() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل أعضاء الأكاديمية');
    return (jsonDecode(response.body) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @override
  void dispose() {
    _memberEmail.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    super.dispose();
  }

  Future<Catalogue> _loadCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/academies/${widget.academyId}/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل مناهج الأكاديمية (HTTP ${response.statusCode})');
    return Catalogue.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }



  Future<void> _createAcademyCourse(String stage) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final id = _courseId.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'schemaVersion': '1.0.0',
          'documentType': 'course',
          'id': id,
          'slug': id.toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'academic': {
            'stage': stage,
            'gradeOrYear': null,
            'subjectId': id,
            'specialtyId': null,
            'qualificationLevel': null,
            'jurisdiction': null,
          },
          'delivery': {'mode': 'self_paced', 'liveProvider': null},
          'language': 'ar',
          'supportedLanguages': ['ar', 'en'],
          'levelRefs': [],
          'assessments': [],
          'instructorIds': [],
          'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء الدورة');
      if (mounted) setState(() {
        _message = 'تم إنشاء الدورة كمسودة خاصة';
        _catalogue = _loadCatalogue();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  Future<void> _setMemberStatus(Map<String, dynamic> member, String status) async {
    if (status == 'suspended') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأكيد تعليق العضوية'),
            content: Text('سيُمنع ${member['email']} من استخدام مساحة الأكاديمية. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تعليق العضوية')),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': member['email'],
          'role': member['role'],
          'status': status,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تعليق آخر مدير نشط أو تغيير دوره. عيّن مديراً نشطاً آخر أولاً.'
            : 'تعذر تحديث حالة العضوية');
      }
      if (mounted) setState(() {
        _message = status == 'active'
            ? 'تم تفعيل عضوية ${member['email']}'
            : 'تم تعليق عضوية ${member['email']}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addMember() async {
    if (_savingMember) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': _memberEmail.text.trim(),
          'role': _memberRole,
          'status': 'active',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تغيير دور آخر مدير نشط. عيّن مديراً نشطاً آخر أولاً.'
            : body is Map ? body['code'] ?? body['title'] : 'تعذر إضافة العضو');
      }
      if (mounted) setState(() {
        _message = 'تم إسناد دور $_memberRole إلى ${_memberEmail.text.trim()}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text('أكاديمية ${widget.academyId}')),
          body: FutureBuilder<Catalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final courses = snapshot.data!.courses;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.role == 'instructor'
                        ? 'الدورات المكلّف بها: ${courses.length}'
                        : 'الدورات والمناهج: ${courses.length}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final course in courses)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                        subtitle: Text('${course['status']} • ${course['reviewStatus']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseDetailPage(
                            academyId: widget.academyId,
                            courseId: course['id'].toString(),
                          ),
                        )),
                      ),
                    ),


                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('إضافة دورة جديدة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _courseId, decoration: const InputDecoration(labelText: 'معرّف الدورة', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleAr, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleEn, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : () {
                        final academy = snapshot.data!.academies.firstWhere(
                          (item) => item['id'] == widget.academyId,
                          orElse: () => {'stage': 'professional'},
                        );
                        _createAcademyCourse(academy['stage']?.toString() ?? 'professional');
                      },
                      child: const Text('إنشاء الدورة كمسودة'),
                    ),
                  ],
                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('أعضاء الأكاديمية وطلبات الانضمام', style: Theme.of(context).textTheme.titleLarge),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _members,
                      builder: (context, memberSnapshot) {
                        if (memberSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (memberSnapshot.hasError) return Text(memberSnapshot.error.toString());
                        final members = memberSnapshot.data!;
                        return Column(
                          children: [
                            for (final member in members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(member['status'] == 'pending' ? Icons.pending_outlined : Icons.person_outline),
                                title: Text(member['email'].toString()),
                                subtitle: Text('${member['role']} • ${member['status']}'),
                                trailing: member['status'] == 'pending'
                                    ? IconButton(
                                        tooltip: 'الموافقة على الانضمام',
                                        icon: const Icon(Icons.check_circle_outline),
                                        onPressed: () => _setMemberStatus(member, 'active'),
                                      )
                                    : member['role'] == 'academy_admin'
                                        ? null
                                        : IconButton(
                                            tooltip: member['status'] == 'suspended'
                                                ? 'إعادة تفعيل العضوية'
                                                : 'تعليق العضوية',
                                            icon: Icon(member['status'] == 'suspended'
                                                ? Icons.play_circle_outline
                                                : Icons.pause_circle_outline),
                                            onPressed: () => _setMemberStatus(
                                              member,
                                              member['status'] == 'suspended' ? 'active' : 'suspended',
                                            ),
                                          ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() => _members = _loadMembers()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('تحديث الأعضاء'),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('إسناد طالب أو مدرب', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _memberEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب الموجود', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _memberRole,
                      decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                      items: const [
                        DropdownMenuItem(value: 'student', child: Text('طالب')),
                        DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                      ],
                      onChanged: _savingMember ? null : (value) => setState(() => _memberRole = value ?? 'student'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : _addMember,
                      child: _savingMember ? const CircularProgressIndicator() : const Text('إسناد العضوية'),
                    ),
                    if (_message != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_message!),
                    ),
  
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    final reference = _providerReference.text.trim();
    if (status == 'paid' && reference.isEmpty) {
      setState(() => _error = 'أدخل مرجع التحويل الصادر عن مزود الدفع قبل تأكيد الدفع.');
      return;
    }
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'هذه الطلبات لا تعني أن الأموال حُوّلت. لا تؤكد حالة «مدفوع» إلا بعد تنفيذ التحويل فعلياً خارج المنصة والتحقق من مرجع المزود.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع التحويل لدى المزود (مطلوب عند تأكيد الدفع)'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing')
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'paid'),
                            child: const Text('تأكيد التحويل كمدفوع'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'شهادات صادرة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => CourseDetailPage(
                                  academyId: item['academyId'].toString(),
                                  courseId: item['courseId'].toString(),
                                ),
                              )),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('متابعة التعلم'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

).hasMatch(path) ||
        RegExp(r'^(c|user)/[A-Za-z0-9._-]{1,100}
    _channelId.clear();
    _channelTitle.clear();
    _channelUrl.clear();
    final result = await _request('GET', '/api/v1/creator/channels');
    if (mounted) {
      setState(() => _channels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _createPlaylist() => _perform(() async {
    final created = await _request('POST', '/api/v1/creator/playlists', body: {
      'title': _playlistTitle.text.trim(),
      'description': _playlistDescription.text.trim(),
      'sourceUrl': _playlistUrl.text.trim(),
    }, accepted: {201});
    _playlistTitle.clear();
    _playlistDescription.clear();
    _playlistUrl.clear();
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() {
        _playlists = (result['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _selectedPlaylistId = created['id']?.toString();
        _playlistItems = [];
      });
    }
  });

  Future<void> _loadPlaylistItems(String playlistId) async {
    final result = await _request(
        'GET', '/api/v1/creator/playlists/$playlistId/items');
    if (mounted) {
      setState(() => _playlistItems = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _addVideo() => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    await _request('POST',
        '/api/v1/creator/playlists/$playlistId/items', body: {
      'videoUrl': _videoUrl.text.trim(),
      'title': _videoTitle.text.trim(),
      'description': _videoDescription.text.trim(),
    }, accepted: {201});
    _videoUrl.clear();
    _videoTitle.clear();
    _videoDescription.clear();
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    final target = index + delta;
    if (target < 0 || target >= _playlistItems.length) return;
    final reordered = List<Map<String, dynamic>>.from(_playlistItems);
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    await _request('PUT',
        '/api/v1/creator/playlists/$playlistId/items/order', body: {
      'itemIds': reordered.map((item) => item['id'].toString()).toList(),
    }, accepted: {204});
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _submitPlaylist(Map<String, dynamic> playlist) =>
      _perform(() async {
    final id = playlist['id'].toString();
    await _request('POST', '/api/v1/creator/playlists/$id/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() => _playlists = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Widget _field(TextEditingController controller, String label,
          {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مساحة المدرس وصانع المحتوى'),
        actions: [
          IconButton(
            tooltip: 'الأرباح وطلبات السحب',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const CreatorEarningsPage(),
            )),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
          IconButton(
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_workspace == null) ...[
            const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
            _field(_educatorName, 'الاسم الذي سيظهر للطلاب'),
            _field(_educatorBio, 'نبذة تعريفية'),
            FilledButton.icon(
              onPressed: _busy ? null : _saveEducatorProfile,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('حفظ الملف التعريفي'),
            ),
            const Divider(height: 28),
            const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
            const SizedBox(height: 12),
            _field(_slug, 'اسم الرابط العام', hint: 'instructor-name'),
            const Text('حدد صفاتك المهنية والتعليمية (يمكن اختيار أكثر من صفة).'),
            ...[
              ('independent_teacher', 'مدرس مستقل'),
              ('professional_trainer', 'مدرب محترف'),
              ('private_tutor', 'مدرس خصوصي'),
              ('university_lecturer', 'محاضر جامعي'),
              ('youtube_educator', 'صانع محتوى تعليمي على YouTube'),
            ].map((option) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(option.$1),
              title: Text(option.$2),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _busy ? null : (selected) {
                setState(() {
                  if (selected == true) {
                    _creatorTypes.add(option.$1);
                  } else {
                    _creatorTypes.remove(option.$1);
                  }
                });
              },
            )),
            FilledButton.icon(
              onPressed: _busy || _creatorTypes.isEmpty ? null : _createWorkspace,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء مساحة المدرس'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(_workspace!['publicSlug']?.toString() ?? 'مساحة صانع المحتوى'),
                subtitle: Text('الحالة: ' + (_workspace!['status']?.toString() ?? '—')),
              ),
            ),
            const SizedBox(height: 20),
            Text('دوراتي التعليمية', style: Theme.of(context).textTheme.titleLarge),
            if (_workspace!['status'] != 'active')
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('يمكنك إنشاء الدورات بعد موافقة الإدارة وتفعيل مساحة المدرس.'),
                ),
              ),
            if (_workspace!['status'] == 'active') ...[
              _field(_courseTitle, 'عنوان الدورة'),
              _field(_courseDescription, 'وصف الدورة'),
              FilledButton.icon(
                onPressed: _busy ? null : _createCourse,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إنشاء دورة تعليمية كمسودة'),
              ),
              if (_courses.isEmpty) const Text('لم تنشئ دورات بعد.'),
              for (final course in _courses)
                Card(
                  child: ListTile(
                    selected: course['id']?.toString() == _selectedCourseId,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(course['title']?.toString() ?? 'دورة تعليمية'),
                    subtitle: Text('الحالة: ' + (course['status']?.toString() ?? 'draft') +
                        ' • الإصدار: ' + (course['version']?.toString() ?? '1')),
                    onTap: _busy ? null : () async {
                      setState(() {
                        _selectedCourseId = course['id'].toString();
                        _loadCourseMetadata(course);
                        _selectedLevelId = null;
                        _selectedUnitId = null;
                        _editingUnitId = null;
                        _editingLessonId = null;
                        _levels = [];
                      });
                      await _loadLevels(course['id'].toString());
                      await _loadAssessments(course['id'].toString());
                    },
                    trailing: course['status'] == 'draft'
                        ? IconButton(
                            tooltip: 'إرسال الدورة للمراجعة',
                            onPressed: _busy ? null : () => _submitCourse(course),
                            icon: const Icon(Icons.send_outlined),
                          )
                        : const Icon(Icons.lock_outline),
                  ),
                ),
              if (_selectedCourseId != null && _courses.any((course) =>
                  course['id'].toString() == _selectedCourseId && course['status'] == 'draft')) ...[
                const Divider(height: 24),
                Text('بيانات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                _field(_editCourseTitleAr, 'اسم الدورة بالعربية'),
                _field(_editCourseTitleEn, 'اسم الدورة بالإنجليزية'),
                _field(_editCourseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 3),
                _field(_editCourseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 3),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _updateCourseMetadata(
                      _courses.firstWhere((item) =>
                          item['id'].toString() == _selectedCourseId)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ بيانات الدورة'),
                ),
                const Divider(height: 24),
                Text('مستويات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_levels.isEmpty) const Text('لم تضف مستويات لهذه الدورة بعد.'),
                for (final level in _levels)
                  ListTile(
                    selected: level['id']?.toString() == _selectedLevelId,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(level['title'] is Map
                        ? (level['title']['ar']?.toString() ?? 'مستوى')
                        : (level['title']?.toString() ?? 'مستوى')),
                    subtitle: Text('الإصدار: ' + (level['version']?.toString() ?? '1')),
                    onTap: () => setState(() {
                      _selectedLevelId = level['id'].toString();
                      _editingUnitId = null;
                      _editingLessonId = null;
                      final units = level['units'] as List? ?? const [];
                      _selectedUnitId = units.isEmpty
                          ? null
                          : (units.first as Map)['id']?.toString();
                    }),
                  ),
                if (_selectedLevelId != null && _levels.any((level) =>
                    level['id'].toString() == _selectedLevelId)) ...[
                  const SizedBox(height: 8),
                  Text('وحدات المستوى المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (var unitIndex = 0;
                      unitIndex < ((_levels.firstWhere((level) =>
                          level['id'].toString() == _selectedLevelId)['units']
                          as List? ?? const []).length);
                      unitIndex++)
                    if ((_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List)[unitIndex] is Map)
                      Builder(builder: (context) {
                        final unit = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List)[unitIndex] as Map;
                        final unitId = unit['id']?.toString() ?? '';
                        final unitCount = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List).length;
                        return ListTile(
                          dense: true,
                          selected: unitId == _selectedUnitId,
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(unit['title'] is Map
                              ? (unit['title']['ar']?.toString() ?? 'وحدة')
                              : 'وحدة'),
                          subtitle: Text('الدروس: ' +
                              ((unit['lessons'] as List?)?.length ?? 0).toString()),
                          onTap: () => setState(() {
                            _selectedUnitId = unitId;
                            _editingLessonId = null;
                            _loadUnitForEdit(Map<String, dynamic>.from(unit));
                          }),
                          trailing: Wrap(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تحريك الوحدة لأعلى',
                                onPressed: _busy || unitIndex == 0
                                    ? null : () => _moveUnit(unitId, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'تحريك الوحدة لأسفل',
                                onPressed: _busy || unitIndex == unitCount - 1
                                    ? null : () => _moveUnit(unitId, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                        );
                      }),
                  if (_selectedUnitId != null) ...[
                    const SizedBox(height: 8),
                    Text('دروس الوحدة المختارة',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final unit in (_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List? ?? const []))
                      if (unit is Map &&
                          unit['id']?.toString() == _selectedUnitId)
                        for (var lessonIndex = 0;
                            lessonIndex < ((unit['lessons'] as List? ?? const []).length);
                            lessonIndex++)
                          if ((unit['lessons'] as List)[lessonIndex] is Map)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.article_outlined),
                              title: Text((unit['lessons'] as List)[lessonIndex]['title'] is Map
                                  ? ((unit['lessons'] as List)[lessonIndex]['title']['ar']?.toString() ?? 'درس')
                                  : ((unit['lessons'] as List)[lessonIndex]['title']?.toString() ?? 'درس')),
                              subtitle: Text('الحالة: ' +
                                  (((unit['lessons'] as List)[lessonIndex]['status'])?.toString() ?? 'draft')),
                              trailing: Wrap(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تحريك لأعلى',
                                    onPressed: _busy || lessonIndex == 0
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'تحريك لأسفل',
                                    onPressed: _busy || lessonIndex == ((unit['lessons'] as List).length - 1)
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  if ((unit['lessons'] as List)[lessonIndex]['status'] == 'draft')
                                    IconButton(
                                      tooltip: 'تعديل الدرس',
                                      onPressed: _busy
                                          ? null
                                          : () => _beginEditLesson(Map<String, dynamic>.from(
                                              (unit['lessons'] as List)[lessonIndex] as Map)),
                                      icon: const Icon(Icons.edit_outlined),
                                    )
                                  else
                                    const Icon(Icons.lock_outline),
                                ],
                              ),
                            ),
                  ],
                  _field(_unitTitle, 'عنوان الوحدة الجديدة بالعربية'),
                  _field(_unitTitleEn, 'عنوان الوحدة الجديدة بالإنجليزية'),
                  if (_editingUnitId != null) ...[
                    _field(_editUnitTitleAr, 'عنوان الوحدة بالعربية'),
                    _field(_editUnitTitleEn, 'عنوان الوحدة بالإنجليزية'),
                    FilledButton.icon(
                      onPressed: _busy ? null : _updateUnitTitle,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ عنوان الوحدة'),
                    ),
                  ],

                  FilledButton.icon(
                    onPressed: _busy ? null : _createUnit,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('إضافة وحدة إلى المستوى'),
                  ),
                ],
                _field(_levelTitle, 'عنوان المستوى الجديد'),
                FilledButton.icon(
                  onPressed: _busy ? null : _createLevel,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة مستوى أولي'),
                ),
                const Divider(height: 28),
                Text('اختبارات الدورة',style:Theme.of(context).textTheme.titleMedium),
                if(_assessments.isEmpty)const Text('لا توجد اختبارات لهذه الدورة بعد.'),
                for(final assessment in _assessments)
                  ListTile(
                    leading:const Icon(Icons.quiz_outlined),
                    title:Text(assessment['title'] is Map
                      ? (assessment['title']['ar']?.toString()??'اختبار')
                      : (assessment['title']?.toString()??'اختبار')),
                    subtitle:Text('الأسئلة: '+((assessment['questions'] as List? ?? const []).length).toString()+
                      ' • الحالة: '+(assessment['status']?.toString()??'draft')),
                  ),
                _field(_assessmentTitle,'عنوان الاختبار'),
                for(var questionIndex=0;questionIndex<_questionDrafts.length;questionIndex++)
                  Card(child:Padding(
                    padding:const EdgeInsets.all(12),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[
                        Expanded(child:Text('السؤال '+(questionIndex+1).toString(),
                          style:Theme.of(context).textTheme.titleSmall)),
                        if(_questionDrafts.length>1)IconButton(
                          tooltip:'حذف السؤال',
                          onPressed:_busy?null:()=>_removeQuestionDraft(questionIndex),
                          icon:const Icon(Icons.delete_outline)),
                      ]),
                      _field(_questionDrafts[questionIndex].prompt,'نص السؤال'),
                      DropdownButtonFormField<String>(
                        value:_questionDrafts[questionIndex].type,
                        decoration:const InputDecoration(labelText:'نوع السؤال'),
                        items:const [
                          DropdownMenuItem(value:'single_choice',child:Text('اختيار واحد')),
                          DropdownMenuItem(value:'multiple_choice',child:Text('اختيارات متعددة')),
                          DropdownMenuItem(value:'short_answer',child:Text('إجابة قصيرة')),
                        ],
                        onChanged:_busy?null:(value)=>setState(()=>
                          _questionDrafts[questionIndex].type=value??'single_choice'),
                      ),
                      const SizedBox(height:8),
                      _field(_questionDrafts[questionIndex].points,'الدرجة'),
                      if(_questionDrafts[questionIndex].type=='short_answer')...[
                        _field(_questionDrafts[questionIndex].correctAnswers,'الإجابات الصحيحة المقبولة (كل إجابة بسطر)',maxLines:3),
                      ]else...[
                        _field(_questionDrafts[questionIndex].options,'الخيارات (كل خيار بسطر)',maxLines:4),
                        _field(_questionDrafts[questionIndex].correctAnswers,
                          _questionDrafts[questionIndex].type=='single_choice'
                            ? 'رقم الخيار الصحيح' : 'أرقام الخيارات الصحيحة مفصولة بفواصل'),
                      ],
                    ]),
                  )),
                OutlinedButton.icon(onPressed:_busy?null:_addQuestionDraft,
                  icon:const Icon(Icons.add),label:const Text('إضافة سؤال')),
                FilledButton.icon(onPressed:_busy?null:_createAssessment,
                  icon:const Icon(Icons.save_outlined),label:const Text('حفظ الاختبار كمسودة')),
                if (_selectedLevelId != null) ...[
                  const Divider(height: 24),
                  Text(_editingLessonId == null ? 'إضافة درس إلى الوحدة' : 'تعديل الدرس المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  _field(_lessonTitle, 'عنوان الدرس بالعربية'),
                  _field(_lessonTitleEn, 'عنوان الدرس بالإنجليزية'),
                  for (var blockIndex = 0;
                      blockIndex < _lessonBlocks.length;
                      blockIndex++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('كتلة المحتوى ' +
                                    (blockIndex + 1).toString())),
                                if (_lessonBlocks.length > 1)
                                  IconButton(
                                    tooltip: 'حذف الكتلة',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeLessonBlock(blockIndex),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              value: _lessonBlocks[blockIndex].type,
                              decoration: const InputDecoration(
                                  labelText: 'نوع المحتوى'),
                              items: const [
                                DropdownMenuItem(value: 'text', child: Text('نص')),
                                DropdownMenuItem(value: 'heading', child: Text('عنوان فرعي')),
                                DropdownMenuItem(value: 'quote', child: Text('اقتباس')),
                                DropdownMenuItem(value: 'callout', child: Text('ملاحظة')),
                                DropdownMenuItem(value: 'code', child: Text('كتلة برمجية')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() =>
                                      _lessonBlocks[blockIndex].type =
                                          value ?? 'text'),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              _lessonBlocks[blockIndex].content,
                              _lessonBlocks[blockIndex].type == 'code'
                                  ? 'محتوى الكود'
                                  : 'النص بالعربية',
                              maxLines: _lessonBlocks[blockIndex].type == 'code'
                                  ? 8
                                  : 4,
                            ),
                            if (_lessonBlocks[blockIndex].type != 'code')
                              _field(
                                _lessonBlocks[blockIndex].contentEn,
                                'النص بالإنجليزية',
                                maxLines: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _lessonBlocks.length >= 100
                        ? null
                        : _addLessonBlock,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة كتلة محتوى'),
                  ),
                  Row(children: [
                    Expanded(child: FilledButton.icon(
                      onPressed: _busy ? null : _createLesson,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_editingLessonId == null ? 'حفظ الدرس كمسودة' : 'حفظ تعديلات الدرس'),
                    )),
                    if (_editingLessonId != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelEditLesson,
                        child: const Text('إلغاء'),
                      ),
                    ],
                  ]),
                ],
              ],
            ],
            const Divider(height: 32),
            Text('قنوات YouTube المرتبطة',
                style: Theme.of(context).textTheme.titleLarge),
            if (_channels.isEmpty) const Text('لم تربط قناة بعد.'),
            for (final channel in _channels)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: Text(channel['channelTitle']?.toString() ?? 'قناة YouTube'),
                  subtitle: Text(
                    (channel['channelUrl']?.toString() ?? '') +
                    ' • حالة التحقق: ' +
                    (channel['verificationStatus']?.toString() ?? 'pending'),
                  ),
                ),
              ),
            _field(_channelTitle, 'اسم القناة'),
            _field(_channelId, 'معرّف القناة على YouTube'),
            _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@yourchannel'),
            FilledButton.icon(
              onPressed: _busy ? null : _linkChannel,
              icon: const Icon(Icons.link),
              label: const Text('ربط قناة YouTube'),
            ),
            const Divider(height: 32),
            Text('قوائم الدروس التعليمية',
                style: Theme.of(context).textTheme.titleLarge),
            _field(_playlistTitle, 'عنوان قائمة الدروس'),
            _field(_playlistDescription, 'وصف القائمة'),
            _field(_playlistUrl, 'رابط قائمة YouTube',
                hint: 'https://www.youtube.com/playlist?list=...'),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlaylist,
              icon: const Icon(Icons.playlist_add),
              label: const Text('إضافة قائمة دروس'),
            ),
            if (_playlists.isEmpty) const Text('لم تضف أي قائمة بعد.'),
            for (final playlist in _playlists)
              Card(
                child: ListTile(
                  selected: playlist['id']?.toString() == _selectedPlaylistId,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(playlist['title']?.toString() ?? 'قائمة تعليمية'),
                  subtitle: Text((playlist['status']?.toString() ?? 'draft') +
                      ' • ' + (playlist['verificationStatus']?.toString() ?? 'unverified')),
                  onTap: _busy ? null : () async {
                    setState(() => _selectedPlaylistId = playlist['id'].toString());
                    await _loadPlaylistItems(playlist['id'].toString());
                  },
                  trailing: playlist['status'] == 'draft'
                      ? IconButton(
                          tooltip: 'إرسال للمراجعة',
                          onPressed: _busy ? null : () => _submitPlaylist(playlist),
                          icon: const Icon(Icons.send_outlined),
                        )
                      : const Icon(Icons.lock_outline),
                ),
              ),
            if (_selectedPlaylistId != null) ...[
              const Divider(height: 32),
              Text('محتوى القائمة المختارة',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_playlistItems.isEmpty)
                const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
              for (var index = 0; index < _playlistItems.length; index++)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(_playlistItems[index]['title']?.toString() ?? 'درس فيديو'),
                  subtitle: Text(_playlistItems[index]['canonicalUrl']?.toString() ?? ''),
                  trailing: Wrap(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        onPressed: _busy || index == 0 ? null : () => _moveItem(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        onPressed: _busy || index == _playlistItems.length - 1
                            ? null : () => _moveItem(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                  onTap: () {
                    final uri = Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString() ?? '');
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
              _field(_videoTitle, 'عنوان الفيديو'),
              _field(_videoUrl, 'رابط فيديو YouTube'),
              _field(_videoDescription, 'وصف الفيديو'),
              FilledButton.icon(
                onPressed: _busy ? null : _addVideo,
                icon: const Icon(Icons.add_link),
                label: const Text('إضافة فيديو إلى القائمة'),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}

class AcademyWorkspacePage extends StatelessWidget {
  const AcademyWorkspacePage({required this.memberships, super.key});

  final List<Map<String, dynamic>> memberships;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مساحة عمل الأكاديميات')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final membership in memberships)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_outlined),
                    title: Text(membership['academyId'].toString()),
                    subtitle: Text('${membership['role']} • ${membership['status']}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: membership['status'] != 'active' ? null : () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AcademyCoursesPage(
                            academyId: membership['academyId'].toString(),
                            role: membership['role'].toString(),
                          ),
                        )),
                  ),
                ),
            ],
          ),
        ),
      );
}

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, required this.role, super.key});
  final String academyId;
  final String role;

  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  late Future<Catalogue> _catalogue;
  late Future<List<Map<String, dynamic>>> _members;
  final _memberEmail = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  String _memberRole = 'student';
  bool _savingMember = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _catalogue = _loadCatalogue();
    _members = widget.role == 'academy_admin' ? _loadMembers() : Future.value(<Map<String, dynamic>>[]);
  }

  Future<List<Map<String, dynamic>>> _loadMembers() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل أعضاء الأكاديمية');
    return (jsonDecode(response.body) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @override
  void dispose() {
    _memberEmail.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    super.dispose();
  }

  Future<Catalogue> _loadCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/academies/${widget.academyId}/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل مناهج الأكاديمية (HTTP ${response.statusCode})');
    return Catalogue.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }



  Future<void> _createAcademyCourse(String stage) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final id = _courseId.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'schemaVersion': '1.0.0',
          'documentType': 'course',
          'id': id,
          'slug': id.toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'academic': {
            'stage': stage,
            'gradeOrYear': null,
            'subjectId': id,
            'specialtyId': null,
            'qualificationLevel': null,
            'jurisdiction': null,
          },
          'delivery': {'mode': 'self_paced', 'liveProvider': null},
          'language': 'ar',
          'supportedLanguages': ['ar', 'en'],
          'levelRefs': [],
          'assessments': [],
          'instructorIds': [],
          'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء الدورة');
      if (mounted) setState(() {
        _message = 'تم إنشاء الدورة كمسودة خاصة';
        _catalogue = _loadCatalogue();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  Future<void> _setMemberStatus(Map<String, dynamic> member, String status) async {
    if (status == 'suspended') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأكيد تعليق العضوية'),
            content: Text('سيُمنع ${member['email']} من استخدام مساحة الأكاديمية. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تعليق العضوية')),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': member['email'],
          'role': member['role'],
          'status': status,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تعليق آخر مدير نشط أو تغيير دوره. عيّن مديراً نشطاً آخر أولاً.'
            : 'تعذر تحديث حالة العضوية');
      }
      if (mounted) setState(() {
        _message = status == 'active'
            ? 'تم تفعيل عضوية ${member['email']}'
            : 'تم تعليق عضوية ${member['email']}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addMember() async {
    if (_savingMember) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': _memberEmail.text.trim(),
          'role': _memberRole,
          'status': 'active',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تغيير دور آخر مدير نشط. عيّن مديراً نشطاً آخر أولاً.'
            : body is Map ? body['code'] ?? body['title'] : 'تعذر إضافة العضو');
      }
      if (mounted) setState(() {
        _message = 'تم إسناد دور $_memberRole إلى ${_memberEmail.text.trim()}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text('أكاديمية ${widget.academyId}')),
          body: FutureBuilder<Catalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final courses = snapshot.data!.courses;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.role == 'instructor'
                        ? 'الدورات المكلّف بها: ${courses.length}'
                        : 'الدورات والمناهج: ${courses.length}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final course in courses)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                        subtitle: Text('${course['status']} • ${course['reviewStatus']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseDetailPage(
                            academyId: widget.academyId,
                            courseId: course['id'].toString(),
                          ),
                        )),
                      ),
                    ),


                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('إضافة دورة جديدة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _courseId, decoration: const InputDecoration(labelText: 'معرّف الدورة', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleAr, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleEn, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : () {
                        final academy = snapshot.data!.academies.firstWhere(
                          (item) => item['id'] == widget.academyId,
                          orElse: () => {'stage': 'professional'},
                        );
                        _createAcademyCourse(academy['stage']?.toString() ?? 'professional');
                      },
                      child: const Text('إنشاء الدورة كمسودة'),
                    ),
                  ],
                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('أعضاء الأكاديمية وطلبات الانضمام', style: Theme.of(context).textTheme.titleLarge),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _members,
                      builder: (context, memberSnapshot) {
                        if (memberSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (memberSnapshot.hasError) return Text(memberSnapshot.error.toString());
                        final members = memberSnapshot.data!;
                        return Column(
                          children: [
                            for (final member in members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(member['status'] == 'pending' ? Icons.pending_outlined : Icons.person_outline),
                                title: Text(member['email'].toString()),
                                subtitle: Text('${member['role']} • ${member['status']}'),
                                trailing: member['status'] == 'pending'
                                    ? IconButton(
                                        tooltip: 'الموافقة على الانضمام',
                                        icon: const Icon(Icons.check_circle_outline),
                                        onPressed: () => _setMemberStatus(member, 'active'),
                                      )
                                    : member['role'] == 'academy_admin'
                                        ? null
                                        : IconButton(
                                            tooltip: member['status'] == 'suspended'
                                                ? 'إعادة تفعيل العضوية'
                                                : 'تعليق العضوية',
                                            icon: Icon(member['status'] == 'suspended'
                                                ? Icons.play_circle_outline
                                                : Icons.pause_circle_outline),
                                            onPressed: () => _setMemberStatus(
                                              member,
                                              member['status'] == 'suspended' ? 'active' : 'suspended',
                                            ),
                                          ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() => _members = _loadMembers()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('تحديث الأعضاء'),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('إسناد طالب أو مدرب', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _memberEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب الموجود', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _memberRole,
                      decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                      items: const [
                        DropdownMenuItem(value: 'student', child: Text('طالب')),
                        DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                      ],
                      onChanged: _savingMember ? null : (value) => setState(() => _memberRole = value ?? 'student'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : _addMember,
                      child: _savingMember ? const CircularProgressIndicator() : const Text('إسناد العضوية'),
                    ),
                    if (_message != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_message!),
                    ),
  
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    final reference = _providerReference.text.trim();
    if (status == 'paid' && reference.isEmpty) {
      setState(() => _error = 'أدخل مرجع التحويل الصادر عن مزود الدفع قبل تأكيد الدفع.');
      return;
    }
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'هذه الطلبات لا تعني أن الأموال حُوّلت. لا تؤكد حالة «مدفوع» إلا بعد تنفيذ التحويل فعلياً خارج المنصة والتحقق من مرجع المزود.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع التحويل لدى المزود (مطلوب عند تأكيد الدفع)'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing')
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'paid'),
                            child: const Text('تأكيد التحويل كمدفوع'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'شهادات صادرة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => CourseDetailPage(
                                  academyId: item['academyId'].toString(),
                                  courseId: item['courseId'].toString(),
                                ),
                              )),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('متابعة التعلم'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

).hasMatch(path);
  }

  Future<void> _linkChannel() => _perform(() async {
    final channelUrl = _channelUrl.text.trim();
    if (!_isSupportedYouTubeChannelUrl(channelUrl)) {
      if (mounted) {
        setState(() => _error =
            'أدخل رابط قناة YouTube صالحاً بصيغة @handle أو /channel/UC… أو /c/… أو /user/… دون رابط فيديو أو قائمة تشغيل.');
      }
      return;
    }
    await _request('POST', '/api/v1/creator/channels/youtube', body: {
      'externalChannelId': _channelId.text.trim(),
      'channelTitle': _channelTitle.text.trim(),
      'channelUrl': channelUrl,
    }, accepted: {201});
    _channelId.clear();
    _channelTitle.clear();
    _channelUrl.clear();
    final result = await _request('GET', '/api/v1/creator/channels');
    if (mounted) {
      setState(() => _channels = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Future<void> _createPlaylist() => _perform(() async {
    final created = await _request('POST', '/api/v1/creator/playlists', body: {
      'title': _playlistTitle.text.trim(),
      'description': _playlistDescription.text.trim(),
      'sourceUrl': _playlistUrl.text.trim(),
    }, accepted: {201});
    _playlistTitle.clear();
    _playlistDescription.clear();
    _playlistUrl.clear();
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() {
        _playlists = (result['_data'] as List? ?? const [])
            .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _selectedPlaylistId = created['id']?.toString();
        _playlistItems = [];
      });
    }
  });

  Future<void> _loadPlaylistItems(String playlistId) async {
    final result = await _request(
        'GET', '/api/v1/creator/playlists/$playlistId/items');
    if (mounted) {
      setState(() => _playlistItems = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  }

  Future<void> _addVideo() => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    await _request('POST',
        '/api/v1/creator/playlists/$playlistId/items', body: {
      'videoUrl': _videoUrl.text.trim(),
      'title': _videoTitle.text.trim(),
      'description': _videoDescription.text.trim(),
    }, accepted: {201});
    _videoUrl.clear();
    _videoTitle.clear();
    _videoDescription.clear();
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final playlistId = _selectedPlaylistId;
    if (playlistId == null) return;
    final target = index + delta;
    if (target < 0 || target >= _playlistItems.length) return;
    final reordered = List<Map<String, dynamic>>.from(_playlistItems);
    final moved = reordered.removeAt(index);
    reordered.insert(target, moved);
    await _request('PUT',
        '/api/v1/creator/playlists/$playlistId/items/order', body: {
      'itemIds': reordered.map((item) => item['id'].toString()).toList(),
    }, accepted: {204});
    await _loadPlaylistItems(playlistId);
  });

  Future<void> _submitPlaylist(Map<String, dynamic> playlist) =>
      _perform(() async {
    final id = playlist['id'].toString();
    await _request('POST', '/api/v1/creator/playlists/$id/submit',
        body: {}, accepted: {200});
    final result = await _request('GET', '/api/v1/creator/playlists');
    if (mounted) {
      setState(() => _playlists = (result['_data'] as List? ?? const [])
          .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList());
    }
  });

  Widget _field(TextEditingController controller, String label,
          {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: controller,
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مساحة المدرس وصانع المحتوى'),
        actions: [
          IconButton(
            tooltip: 'الأرباح وطلبات السحب',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const CreatorEarningsPage(),
            )),
            icon: const Icon(Icons.account_balance_wallet_outlined),
          ),
          IconButton(
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!),
              ),
            ),
          if (_busy) const LinearProgressIndicator(),
          if (_workspace == null) ...[
            const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
            _field(_educatorName, 'الاسم الذي سيظهر للطلاب'),
            _field(_educatorBio, 'نبذة تعريفية'),
            FilledButton.icon(
              onPressed: _busy ? null : _saveEducatorProfile,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('حفظ الملف التعريفي'),
            ),
            const Divider(height: 28),
            const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
            const SizedBox(height: 12),
            _field(_slug, 'اسم الرابط العام', hint: 'instructor-name'),
            const Text('حدد صفاتك المهنية والتعليمية (يمكن اختيار أكثر من صفة).'),
            ...[
              ('independent_teacher', 'مدرس مستقل'),
              ('professional_trainer', 'مدرب محترف'),
              ('private_tutor', 'مدرس خصوصي'),
              ('university_lecturer', 'محاضر جامعي'),
              ('youtube_educator', 'صانع محتوى تعليمي على YouTube'),
            ].map((option) => CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(option.$1),
              title: Text(option.$2),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: _busy ? null : (selected) {
                setState(() {
                  if (selected == true) {
                    _creatorTypes.add(option.$1);
                  } else {
                    _creatorTypes.remove(option.$1);
                  }
                });
              },
            )),
            FilledButton.icon(
              onPressed: _busy || _creatorTypes.isEmpty ? null : _createWorkspace,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء مساحة المدرس'),
            ),
          ] else ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined),
                title: Text(_workspace!['publicSlug']?.toString() ?? 'مساحة صانع المحتوى'),
                subtitle: Text('الحالة: ' + (_workspace!['status']?.toString() ?? '—')),
              ),
            ),
            const SizedBox(height: 20),
            Text('دوراتي التعليمية', style: Theme.of(context).textTheme.titleLarge),
            if (_workspace!['status'] != 'active')
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('يمكنك إنشاء الدورات بعد موافقة الإدارة وتفعيل مساحة المدرس.'),
                ),
              ),
            if (_workspace!['status'] == 'active') ...[
              _field(_courseTitle, 'عنوان الدورة'),
              _field(_courseDescription, 'وصف الدورة'),
              FilledButton.icon(
                onPressed: _busy ? null : _createCourse,
                icon: const Icon(Icons.add_box_outlined),
                label: const Text('إنشاء دورة تعليمية كمسودة'),
              ),
              if (_courses.isEmpty) const Text('لم تنشئ دورات بعد.'),
              for (final course in _courses)
                Card(
                  child: ListTile(
                    selected: course['id']?.toString() == _selectedCourseId,
                    leading: const Icon(Icons.menu_book_outlined),
                    title: Text(course['title']?.toString() ?? 'دورة تعليمية'),
                    subtitle: Text('الحالة: ' + (course['status']?.toString() ?? 'draft') +
                        ' • الإصدار: ' + (course['version']?.toString() ?? '1')),
                    onTap: _busy ? null : () async {
                      setState(() {
                        _selectedCourseId = course['id'].toString();
                        _loadCourseMetadata(course);
                        _selectedLevelId = null;
                        _selectedUnitId = null;
                        _editingUnitId = null;
                        _editingLessonId = null;
                        _levels = [];
                      });
                      await _loadLevels(course['id'].toString());
                      await _loadAssessments(course['id'].toString());
                    },
                    trailing: course['status'] == 'draft'
                        ? IconButton(
                            tooltip: 'إرسال الدورة للمراجعة',
                            onPressed: _busy ? null : () => _submitCourse(course),
                            icon: const Icon(Icons.send_outlined),
                          )
                        : const Icon(Icons.lock_outline),
                  ),
                ),
              if (_selectedCourseId != null && _courses.any((course) =>
                  course['id'].toString() == _selectedCourseId && course['status'] == 'draft')) ...[
                const Divider(height: 24),
                Text('بيانات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                _field(_editCourseTitleAr, 'اسم الدورة بالعربية'),
                _field(_editCourseTitleEn, 'اسم الدورة بالإنجليزية'),
                _field(_editCourseDescriptionAr, 'وصف الدورة بالعربية', maxLines: 3),
                _field(_editCourseDescriptionEn, 'وصف الدورة بالإنجليزية', maxLines: 3),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _updateCourseMetadata(
                      _courses.firstWhere((item) =>
                          item['id'].toString() == _selectedCourseId)),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('حفظ بيانات الدورة'),
                ),
                const Divider(height: 24),
                Text('مستويات الدورة المختارة',
                    style: Theme.of(context).textTheme.titleMedium),
                if (_levels.isEmpty) const Text('لم تضف مستويات لهذه الدورة بعد.'),
                for (final level in _levels)
                  ListTile(
                    selected: level['id']?.toString() == _selectedLevelId,
                    leading: const Icon(Icons.layers_outlined),
                    title: Text(level['title'] is Map
                        ? (level['title']['ar']?.toString() ?? 'مستوى')
                        : (level['title']?.toString() ?? 'مستوى')),
                    subtitle: Text('الإصدار: ' + (level['version']?.toString() ?? '1')),
                    onTap: () => setState(() {
                      _selectedLevelId = level['id'].toString();
                      _editingUnitId = null;
                      _editingLessonId = null;
                      final units = level['units'] as List? ?? const [];
                      _selectedUnitId = units.isEmpty
                          ? null
                          : (units.first as Map)['id']?.toString();
                    }),
                  ),
                if (_selectedLevelId != null && _levels.any((level) =>
                    level['id'].toString() == _selectedLevelId)) ...[
                  const SizedBox(height: 8),
                  Text('وحدات المستوى المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (var unitIndex = 0;
                      unitIndex < ((_levels.firstWhere((level) =>
                          level['id'].toString() == _selectedLevelId)['units']
                          as List? ?? const []).length);
                      unitIndex++)
                    if ((_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List)[unitIndex] is Map)
                      Builder(builder: (context) {
                        final unit = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List)[unitIndex] as Map;
                        final unitId = unit['id']?.toString() ?? '';
                        final unitCount = (_levels.firstWhere((level) =>
                            level['id'].toString() == _selectedLevelId)['units']
                            as List).length;
                        return ListTile(
                          dense: true,
                          selected: unitId == _selectedUnitId,
                          leading: const Icon(Icons.folder_open_outlined),
                          title: Text(unit['title'] is Map
                              ? (unit['title']['ar']?.toString() ?? 'وحدة')
                              : 'وحدة'),
                          subtitle: Text('الدروس: ' +
                              ((unit['lessons'] as List?)?.length ?? 0).toString()),
                          onTap: () => setState(() {
                            _selectedUnitId = unitId;
                            _editingLessonId = null;
                            _loadUnitForEdit(Map<String, dynamic>.from(unit));
                          }),
                          trailing: Wrap(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تحريك الوحدة لأعلى',
                                onPressed: _busy || unitIndex == 0
                                    ? null : () => _moveUnit(unitId, -1),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: 'تحريك الوحدة لأسفل',
                                onPressed: _busy || unitIndex == unitCount - 1
                                    ? null : () => _moveUnit(unitId, 1),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                            ],
                          ),
                        );
                      }),
                  if (_selectedUnitId != null) ...[
                    const SizedBox(height: 8),
                    Text('دروس الوحدة المختارة',
                        style: Theme.of(context).textTheme.titleSmall),
                    for (final unit in (_levels.firstWhere((level) =>
                        level['id'].toString() == _selectedLevelId)['units']
                        as List? ?? const []))
                      if (unit is Map &&
                          unit['id']?.toString() == _selectedUnitId)
                        for (var lessonIndex = 0;
                            lessonIndex < ((unit['lessons'] as List? ?? const []).length);
                            lessonIndex++)
                          if ((unit['lessons'] as List)[lessonIndex] is Map)
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.article_outlined),
                              title: Text((unit['lessons'] as List)[lessonIndex]['title'] is Map
                                  ? ((unit['lessons'] as List)[lessonIndex]['title']['ar']?.toString() ?? 'درس')
                                  : ((unit['lessons'] as List)[lessonIndex]['title']?.toString() ?? 'درس')),
                              subtitle: Text('الحالة: ' +
                                  (((unit['lessons'] as List)[lessonIndex]['status'])?.toString() ?? 'draft')),
                              trailing: Wrap(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'تحريك لأعلى',
                                    onPressed: _busy || lessonIndex == 0
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), -1),
                                    icon: const Icon(Icons.arrow_upward),
                                  ),
                                  IconButton(
                                    tooltip: 'تحريك لأسفل',
                                    onPressed: _busy || lessonIndex == ((unit['lessons'] as List).length - 1)
                                        ? null
                                        : () => _moveLesson(_selectedUnitId!,
                                            (unit['lessons'] as List)[lessonIndex]['id'].toString(), 1),
                                    icon: const Icon(Icons.arrow_downward),
                                  ),
                                  if ((unit['lessons'] as List)[lessonIndex]['status'] == 'draft')
                                    IconButton(
                                      tooltip: 'تعديل الدرس',
                                      onPressed: _busy
                                          ? null
                                          : () => _beginEditLesson(Map<String, dynamic>.from(
                                              (unit['lessons'] as List)[lessonIndex] as Map)),
                                      icon: const Icon(Icons.edit_outlined),
                                    )
                                  else
                                    const Icon(Icons.lock_outline),
                                ],
                              ),
                            ),
                  ],
                  _field(_unitTitle, 'عنوان الوحدة الجديدة بالعربية'),
                  _field(_unitTitleEn, 'عنوان الوحدة الجديدة بالإنجليزية'),
                  if (_editingUnitId != null) ...[
                    _field(_editUnitTitleAr, 'عنوان الوحدة بالعربية'),
                    _field(_editUnitTitleEn, 'عنوان الوحدة بالإنجليزية'),
                    FilledButton.icon(
                      onPressed: _busy ? null : _updateUnitTitle,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ عنوان الوحدة'),
                    ),
                  ],

                  FilledButton.icon(
                    onPressed: _busy ? null : _createUnit,
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('إضافة وحدة إلى المستوى'),
                  ),
                ],
                _field(_levelTitle, 'عنوان المستوى الجديد'),
                FilledButton.icon(
                  onPressed: _busy ? null : _createLevel,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة مستوى أولي'),
                ),
                const Divider(height: 28),
                Text('اختبارات الدورة',style:Theme.of(context).textTheme.titleMedium),
                if(_assessments.isEmpty)const Text('لا توجد اختبارات لهذه الدورة بعد.'),
                for(final assessment in _assessments)
                  ListTile(
                    leading:const Icon(Icons.quiz_outlined),
                    title:Text(assessment['title'] is Map
                      ? (assessment['title']['ar']?.toString()??'اختبار')
                      : (assessment['title']?.toString()??'اختبار')),
                    subtitle:Text('الأسئلة: '+((assessment['questions'] as List? ?? const []).length).toString()+
                      ' • الحالة: '+(assessment['status']?.toString()??'draft')),
                  ),
                _field(_assessmentTitle,'عنوان الاختبار'),
                for(var questionIndex=0;questionIndex<_questionDrafts.length;questionIndex++)
                  Card(child:Padding(
                    padding:const EdgeInsets.all(12),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[
                        Expanded(child:Text('السؤال '+(questionIndex+1).toString(),
                          style:Theme.of(context).textTheme.titleSmall)),
                        if(_questionDrafts.length>1)IconButton(
                          tooltip:'حذف السؤال',
                          onPressed:_busy?null:()=>_removeQuestionDraft(questionIndex),
                          icon:const Icon(Icons.delete_outline)),
                      ]),
                      _field(_questionDrafts[questionIndex].prompt,'نص السؤال'),
                      DropdownButtonFormField<String>(
                        value:_questionDrafts[questionIndex].type,
                        decoration:const InputDecoration(labelText:'نوع السؤال'),
                        items:const [
                          DropdownMenuItem(value:'single_choice',child:Text('اختيار واحد')),
                          DropdownMenuItem(value:'multiple_choice',child:Text('اختيارات متعددة')),
                          DropdownMenuItem(value:'short_answer',child:Text('إجابة قصيرة')),
                        ],
                        onChanged:_busy?null:(value)=>setState(()=>
                          _questionDrafts[questionIndex].type=value??'single_choice'),
                      ),
                      const SizedBox(height:8),
                      _field(_questionDrafts[questionIndex].points,'الدرجة'),
                      if(_questionDrafts[questionIndex].type=='short_answer')...[
                        _field(_questionDrafts[questionIndex].correctAnswers,'الإجابات الصحيحة المقبولة (كل إجابة بسطر)',maxLines:3),
                      ]else...[
                        _field(_questionDrafts[questionIndex].options,'الخيارات (كل خيار بسطر)',maxLines:4),
                        _field(_questionDrafts[questionIndex].correctAnswers,
                          _questionDrafts[questionIndex].type=='single_choice'
                            ? 'رقم الخيار الصحيح' : 'أرقام الخيارات الصحيحة مفصولة بفواصل'),
                      ],
                    ]),
                  )),
                OutlinedButton.icon(onPressed:_busy?null:_addQuestionDraft,
                  icon:const Icon(Icons.add),label:const Text('إضافة سؤال')),
                FilledButton.icon(onPressed:_busy?null:_createAssessment,
                  icon:const Icon(Icons.save_outlined),label:const Text('حفظ الاختبار كمسودة')),
                if (_selectedLevelId != null) ...[
                  const Divider(height: 24),
                  Text(_editingLessonId == null ? 'إضافة درس إلى الوحدة' : 'تعديل الدرس المحدد',
                      style: Theme.of(context).textTheme.titleSmall),
                  _field(_lessonTitle, 'عنوان الدرس بالعربية'),
                  _field(_lessonTitleEn, 'عنوان الدرس بالإنجليزية'),
                  for (var blockIndex = 0;
                      blockIndex < _lessonBlocks.length;
                      blockIndex++)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(child: Text('كتلة المحتوى ' +
                                    (blockIndex + 1).toString())),
                                if (_lessonBlocks.length > 1)
                                  IconButton(
                                    tooltip: 'حذف الكتلة',
                                    onPressed: _busy
                                        ? null
                                        : () => _removeLessonBlock(blockIndex),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              value: _lessonBlocks[blockIndex].type,
                              decoration: const InputDecoration(
                                  labelText: 'نوع المحتوى'),
                              items: const [
                                DropdownMenuItem(value: 'text', child: Text('نص')),
                                DropdownMenuItem(value: 'heading', child: Text('عنوان فرعي')),
                                DropdownMenuItem(value: 'quote', child: Text('اقتباس')),
                                DropdownMenuItem(value: 'callout', child: Text('ملاحظة')),
                                DropdownMenuItem(value: 'code', child: Text('كتلة برمجية')),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() =>
                                      _lessonBlocks[blockIndex].type =
                                          value ?? 'text'),
                            ),
                            const SizedBox(height: 8),
                            _field(
                              _lessonBlocks[blockIndex].content,
                              _lessonBlocks[blockIndex].type == 'code'
                                  ? 'محتوى الكود'
                                  : 'النص بالعربية',
                              maxLines: _lessonBlocks[blockIndex].type == 'code'
                                  ? 8
                                  : 4,
                            ),
                            if (_lessonBlocks[blockIndex].type != 'code')
                              _field(
                                _lessonBlocks[blockIndex].contentEn,
                                'النص بالإنجليزية',
                                maxLines: 4,
                              ),
                          ],
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy || _lessonBlocks.length >= 100
                        ? null
                        : _addLessonBlock,
                    icon: const Icon(Icons.add),
                    label: const Text('إضافة كتلة محتوى'),
                  ),
                  Row(children: [
                    Expanded(child: FilledButton.icon(
                      onPressed: _busy ? null : _createLesson,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_editingLessonId == null ? 'حفظ الدرس كمسودة' : 'حفظ تعديلات الدرس'),
                    )),
                    if (_editingLessonId != null) ...[
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy ? null : _cancelEditLesson,
                        child: const Text('إلغاء'),
                      ),
                    ],
                  ]),
                ],
              ],
            ],
            const Divider(height: 32),
            Text('قنوات YouTube المرتبطة',
                style: Theme.of(context).textTheme.titleLarge),
            if (_channels.isEmpty) const Text('لم تربط قناة بعد.'),
            for (final channel in _channels)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: Text(channel['channelTitle']?.toString() ?? 'قناة YouTube'),
                  subtitle: Text(
                    (channel['channelUrl']?.toString() ?? '') +
                    ' • حالة التحقق: ' +
                    (channel['verificationStatus']?.toString() ?? 'pending'),
                  ),
                ),
              ),
            _field(_channelTitle, 'اسم القناة'),
            _field(_channelId, 'معرّف القناة على YouTube'),
            _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@yourchannel'),
            FilledButton.icon(
              onPressed: _busy ? null : _linkChannel,
              icon: const Icon(Icons.link),
              label: const Text('ربط قناة YouTube'),
            ),
            const Divider(height: 32),
            Text('قوائم الدروس التعليمية',
                style: Theme.of(context).textTheme.titleLarge),
            _field(_playlistTitle, 'عنوان قائمة الدروس'),
            _field(_playlistDescription, 'وصف القائمة'),
            _field(_playlistUrl, 'رابط قائمة YouTube',
                hint: 'https://www.youtube.com/playlist?list=...'),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlaylist,
              icon: const Icon(Icons.playlist_add),
              label: const Text('إضافة قائمة دروس'),
            ),
            if (_playlists.isEmpty) const Text('لم تضف أي قائمة بعد.'),
            for (final playlist in _playlists)
              Card(
                child: ListTile(
                  selected: playlist['id']?.toString() == _selectedPlaylistId,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(playlist['title']?.toString() ?? 'قائمة تعليمية'),
                  subtitle: Text((playlist['status']?.toString() ?? 'draft') +
                      ' • ' + (playlist['verificationStatus']?.toString() ?? 'unverified')),
                  onTap: _busy ? null : () async {
                    setState(() => _selectedPlaylistId = playlist['id'].toString());
                    await _loadPlaylistItems(playlist['id'].toString());
                  },
                  trailing: playlist['status'] == 'draft'
                      ? IconButton(
                          tooltip: 'إرسال للمراجعة',
                          onPressed: _busy ? null : () => _submitPlaylist(playlist),
                          icon: const Icon(Icons.send_outlined),
                        )
                      : const Icon(Icons.lock_outline),
                ),
              ),
            if (_selectedPlaylistId != null) ...[
              const Divider(height: 32),
              Text('محتوى القائمة المختارة',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_playlistItems.isEmpty)
                const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
              for (var index = 0; index < _playlistItems.length; index++)
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(_playlistItems[index]['title']?.toString() ?? 'درس فيديو'),
                  subtitle: Text(_playlistItems[index]['canonicalUrl']?.toString() ?? ''),
                  trailing: Wrap(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'تحريك لأعلى',
                        onPressed: _busy || index == 0 ? null : () => _moveItem(index, -1),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: 'تحريك لأسفل',
                        onPressed: _busy || index == _playlistItems.length - 1
                            ? null : () => _moveItem(index, 1),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
                  onTap: () {
                    final uri = Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString() ?? '');
                    if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                ),
              _field(_videoTitle, 'عنوان الفيديو'),
              _field(_videoUrl, 'رابط فيديو YouTube'),
              _field(_videoDescription, 'وصف الفيديو'),
              FilledButton.icon(
                onPressed: _busy ? null : _addVideo,
                icon: const Icon(Icons.add_link),
                label: const Text('إضافة فيديو إلى القائمة'),
              ),
            ],
          ],
        ],
      ),
    ),
  );
}

class AcademyWorkspacePage extends StatelessWidget {
  const AcademyWorkspacePage({required this.memberships, super.key});

  final List<Map<String, dynamic>> memberships;

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('مساحة عمل الأكاديميات')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final membership in memberships)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_outlined),
                    title: Text(membership['academyId'].toString()),
                    subtitle: Text('${membership['role']} • ${membership['status']}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: membership['status'] != 'active' ? null : () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => AcademyCoursesPage(
                            academyId: membership['academyId'].toString(),
                            role: membership['role'].toString(),
                          ),
                        )),
                  ),
                ),
            ],
          ),
        ),
      );
}

class AcademyCoursesPage extends StatefulWidget {
  const AcademyCoursesPage({required this.academyId, required this.role, super.key});
  final String academyId;
  final String role;

  @override
  State<AcademyCoursesPage> createState() => _AcademyCoursesPageState();
}

class _AcademyCoursesPageState extends State<AcademyCoursesPage> {
  late Future<Catalogue> _catalogue;
  late Future<List<Map<String, dynamic>>> _members;
  final _memberEmail = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  String _memberRole = 'student';
  bool _savingMember = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _catalogue = _loadCatalogue();
    _members = widget.role == 'academy_admin' ? _loadMembers() : Future.value(<Map<String, dynamic>>[]);
  }

  Future<List<Map<String, dynamic>>> _loadMembers() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل أعضاء الأكاديمية');
    return (jsonDecode(response.body) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  @override
  void dispose() {
    _memberEmail.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    super.dispose();
  }

  Future<Catalogue> _loadCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/academies/${widget.academyId}/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw Exception('تعذر تحميل مناهج الأكاديمية (HTTP ${response.statusCode})');
    return Catalogue.fromJson(Map<String, dynamic>.from(jsonDecode(response.body) as Map));
  }



  Future<void> _createAcademyCourse(String stage) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final id = _courseId.text.trim();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'schemaVersion': '1.0.0',
          'documentType': 'course',
          'id': id,
          'slug': id.toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'academic': {
            'stage': stage,
            'gradeOrYear': null,
            'subjectId': id,
            'specialtyId': null,
            'qualificationLevel': null,
            'jurisdiction': null,
          },
          'delivery': {'mode': 'self_paced', 'liveProvider': null},
          'language': 'ar',
          'supportedLanguages': ['ar', 'en'],
          'levelRefs': [],
          'assessments': [],
          'instructorIds': [],
          'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر إنشاء الدورة');
      if (mounted) setState(() {
        _message = 'تم إنشاء الدورة كمسودة خاصة';
        _catalogue = _loadCatalogue();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  Future<void> _setMemberStatus(Map<String, dynamic> member, String status) async {
    if (status == 'suspended') {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('تأكيد تعليق العضوية'),
            content: Text('سيُمنع ${member['email']} من استخدام مساحة الأكاديمية. هل تريد المتابعة؟'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('تعليق العضوية')),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': member['email'],
          'role': member['role'],
          'status': status,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تعليق آخر مدير نشط أو تغيير دوره. عيّن مديراً نشطاً آخر أولاً.'
            : 'تعذر تحديث حالة العضوية');
      }
      if (mounted) setState(() {
        _message = status == 'active'
            ? 'تم تفعيل عضوية ${member['email']}'
            : 'تم تعليق عضوية ${member['email']}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _addMember() async {
    if (_savingMember) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _savingMember = true;
      _message = null;
    });
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/members'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'email': _memberEmail.text.trim(),
          'role': _memberRole,
          'status': 'active',
        }),
      ).timeout(const Duration(seconds: 15));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'last_active_academy_admin'
            ? 'لا يمكن تغيير دور آخر مدير نشط. عيّن مديراً نشطاً آخر أولاً.'
            : body is Map ? body['code'] ?? body['title'] : 'تعذر إضافة العضو');
      }
      if (mounted) setState(() {
        _message = 'تم إسناد دور $_memberRole إلى ${_memberEmail.text.trim()}';
        _members = _loadMembers();
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingMember = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text('أكاديمية ${widget.academyId}')),
          body: FutureBuilder<Catalogue>(
            future: _catalogue,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final courses = snapshot.data!.courses;
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.role == 'instructor'
                        ? 'الدورات المكلّف بها: ${courses.length}'
                        : 'الدورات والمناهج: ${courses.length}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final course in courses)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.menu_book_outlined),
                        title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                        subtitle: Text('${course['status']} • ${course['reviewStatus']}'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseDetailPage(
                            academyId: widget.academyId,
                            courseId: course['id'].toString(),
                          ),
                        )),
                      ),
                    ),


                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('إضافة دورة جديدة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(controller: _courseId, decoration: const InputDecoration(labelText: 'معرّف الدورة', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleAr, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    TextField(controller: _courseTitleEn, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : () {
                        final academy = snapshot.data!.academies.firstWhere(
                          (item) => item['id'] == widget.academyId,
                          orElse: () => {'stage': 'professional'},
                        );
                        _createAcademyCourse(academy['stage']?.toString() ?? 'professional');
                      },
                      child: const Text('إنشاء الدورة كمسودة'),
                    ),
                  ],
                  if (widget.role == 'academy_admin') ...[
                    const Divider(height: 32),
                    Text('أعضاء الأكاديمية وطلبات الانضمام', style: Theme.of(context).textTheme.titleLarge),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _members,
                      builder: (context, memberSnapshot) {
                        if (memberSnapshot.connectionState == ConnectionState.waiting) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (memberSnapshot.hasError) return Text(memberSnapshot.error.toString());
                        final members = memberSnapshot.data!;
                        return Column(
                          children: [
                            for (final member in members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(member['status'] == 'pending' ? Icons.pending_outlined : Icons.person_outline),
                                title: Text(member['email'].toString()),
                                subtitle: Text('${member['role']} • ${member['status']}'),
                                trailing: member['status'] == 'pending'
                                    ? IconButton(
                                        tooltip: 'الموافقة على الانضمام',
                                        icon: const Icon(Icons.check_circle_outline),
                                        onPressed: () => _setMemberStatus(member, 'active'),
                                      )
                                    : member['role'] == 'academy_admin'
                                        ? null
                                        : IconButton(
                                            tooltip: member['status'] == 'suspended'
                                                ? 'إعادة تفعيل العضوية'
                                                : 'تعليق العضوية',
                                            icon: Icon(member['status'] == 'suspended'
                                                ? Icons.play_circle_outline
                                                : Icons.pause_circle_outline),
                                            onPressed: () => _setMemberStatus(
                                              member,
                                              member['status'] == 'suspended' ? 'active' : 'suspended',
                                            ),
                                          ),
                              ),
                            TextButton.icon(
                              onPressed: () => setState(() => _members = _loadMembers()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('تحديث الأعضاء'),
                            ),
                          ],
                        );
                      },
                    ),
                    const Divider(height: 32),
                    Text('إسناد طالب أو مدرب', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _memberEmail,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب الموجود', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _memberRole,
                      decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                      items: const [
                        DropdownMenuItem(value: 'student', child: Text('طالب')),
                        DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                      ],
                      onChanged: _savingMember ? null : (value) => setState(() => _memberRole = value ?? 'student'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingMember ? null : _addMember,
                      child: _savingMember ? const CircularProgressIndicator() : const Text('إسناد العضوية'),
                    ),
                    if (_message != null) Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_message!),
                    ),
  
                  ],
                ],
              );
            },
          ),
        ),
      );
}

class AdminPayoutReviewPage extends StatefulWidget {
  const AdminPayoutReviewPage({super.key});

  @override
  State<AdminPayoutReviewPage> createState() => _AdminPayoutReviewPageState();
}

class _AdminPayoutReviewPageState extends State<AdminPayoutReviewPage> {
  final _providerReference = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _providerReference.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة المدير. سجّل الدخول مجدداً.');
    return token;
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _items = (decoded as List)
          .whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(String id, String status) async {
    if (_busy) return;
    final reference = _providerReference.text.trim();
    if (status == 'paid' && reference.isEmpty) {
      setState(() => _error = 'أدخل مرجع التحويل الصادر عن مزود الدفع قبل تأكيد الدفع.');
      return;
    }
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts/$id/review'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'status': status,
          'providerPayoutReference': reference.isEmpty ? null : reference,
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(decoded is Map
            ? decoded['code'] ?? 'HTTP ${response.statusCode}'
            : 'HTTP ${response.statusCode}');
      }
      if (mounted) setState(() => _message =
          'تم تحديث طلب السحب إلى الحالة: ${decoded['status'] ?? status}');
      await _loadAfterReview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadAfterReview() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/billing/payouts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200 && mounted) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as List;
        setState(() => _items = decoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList());
      }
    } catch (_) {
      // The mutation result is already confirmed; retain the current queue if refresh fails.
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('مراجعة طلبات سحب المدرسين'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'هذه الطلبات لا تعني أن الأموال حُوّلت. لا تؤكد حالة «مدفوع» إلا بعد تنفيذ التحويل فعلياً خارج المنصة والتحقق من مرجع المزود.',
          ),
          const SizedBox(height: 12),
          _field(_providerReference, 'مرجع التحويل لدى المزود (مطلوب عند تأكيد الدفع)'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!)),
            ),
          if (_message != null)
            Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_message!))),
          if (!_busy && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('لا توجد طلبات سحب مفتوحة حالياً.')),
            ),
          for (final item in _items)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${item['amountMinor']} ${item['currencyCode']} • ${item['status']}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText('المدرس: ${item['creatorProfileId']}'),
                    SelectableText('المزود: ${item['payoutProvider']}'),
                    SelectableText('مرجع الوجهة: ${item['destinationReference']}'),
                    Text('تاريخ الطلب: ${item['createdAt']}'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'under_review'),
                          child: const Text('قيد المراجعة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'approved'),
                          child: const Text('موافقة'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : () => _review(item['id'].toString(), 'rejected'),
                          child: const Text('رفض'),
                        ),
                        if (item['status'] == 'approved')
                          OutlinedButton(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'processing'),
                            child: const Text('بدء تنفيذ التحويل'),
                          ),
                        if (item['status'] == 'processing')
                          FilledButton.tonal(
                            onPressed: _busy
                                ? null : () => _review(item['id'].toString(), 'paid'),
                            child: const Text('تأكيد التحويل كمدفوع'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _field(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ),
  );
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _academyId = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _userEmail = TextEditingController();
  final _userPassword = TextEditingController();
  final _userAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _commissionCreatorId = TextEditingController();
  final _commissionCountry = TextEditingController();
  final _commissionBasisPoints = TextEditingController(text: '1500');
  final _providerCountry = TextEditingController();
  final _providerCurrency = TextEditingController(text: 'USD');
  final _billingPlanKey = TextEditingController();
  final _billingPlanNameAr = TextEditingController();
  final _billingPlanNameEn = TextEditingController();
  final _billingPlanId = TextEditingController();
  final _billingPriceCountry = TextEditingController();
  final _billingPriceCurrency = TextEditingController(text: 'USD');
  final _billingPriceAmountMinor = TextEditingController();
  final _billingPriceReason = TextEditingController();
  String _billingInterval = 'monthly';
  String _billingPriceProvider = 'web';
  String _commissionProductType = 'course';
  String _sandboxProviderStatus = 'disabled';
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _membershipRole = 'student';
  int _courseVersion = 1;
  bool _busy = false;
  String? _message;
  late Future<Catalogue> _adminCatalogue;

  @override
  void initState() {
    super.initState();
    _adminCatalogue = _loadAdminCatalogue();
  }

  Future<Catalogue> _loadAdminCatalogue() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول بحساب المدير العام.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/catalog/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل فهرس الإدارة (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return Catalogue.fromJson(Map<String, dynamic>.from(decoded as Map));
  }

  @override
  void dispose() {
    for (final controller in [
      _academyId, _academyAr, _academyEn, _userEmail, _userPassword,
      _userAcademy, _courseId, _courseTitleAr, _courseTitleEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _commissionCreatorId, _commissionCountry, _commissionBasisPoints,
      _providerCountry, _providerCurrency,
      _billingPlanKey, _billingPlanNameAr, _billingPlanNameEn, _billingPlanId,
      _billingPriceCountry, _billingPriceCurrency, _billingPriceAmountMinor, _billingPriceReason,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> payload) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    final response = await http.post(
      Uri.parse('$apiBaseUrl$path'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map ? decoded['code'] ?? decoded['title'] ?? 'HTTP ${response.statusCode}' : 'HTTP ${response.statusCode}');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createBillingPlan() => _run(() async {
    final key = _billingPlanKey.text.trim().toLowerCase();
    final nameAr = _billingPlanNameAr.text.trim();
    final nameEn = _billingPlanNameEn.text.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,63}$').hasMatch(key)) {
      throw Exception('مفتاح الخطة يجب أن يكون من 2 إلى 64 حرفاً لاتينياً أو رقماً أو - أو _.');
    }
    if (nameAr.length < 2 || nameEn.length < 2) {
      throw Exception('أدخل اسم الخطة بالعربية والإنجليزية.');
    }
    final result = await _post('/api/v1/admin/billing/plans', {
      'planKey': key,
      'displayName': {'ar': nameAr, 'en': nameEn},
      'billingInterval': _billingInterval,
    });
    _billingPlanId.text = result['id']?.toString() ?? '';
    if (mounted) setState(() => _message =
        'تم إنشاء الخطة. معرّفها: ${_billingPlanId.text}. استخدمه لتحديد أسعار البلدان والعملات.');
  });

  Future<void> _saveBillingPrice() => _run(() async {
    final planId = _billingPlanId.text.trim();
    final country = _billingPriceCountry.text.trim().toUpperCase();
    final currency = _billingPriceCurrency.text.trim().toUpperCase();
    final amount = int.tryParse(_billingPriceAmountMinor.text.trim());
    final reason = _billingPriceReason.text.trim();
    if (!RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(planId)) throw Exception('أدخل معرّف خطة UUID صحيحاً.');
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف.');
    }
    if (amount == null || amount < 0) throw Exception('أدخل السعر بأصغر وحدة للعملة.');
    if (reason.length < 3 || reason.length > 500) {
      throw Exception('اكتب سبب تغيير السعر (3 إلى 500 محرف).');
    }
    await _post('/api/v1/admin/billing/plans/$planId/prices', {
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'amountMinor': amount,
      'provider': _billingPriceProvider,
      'providerProductId': null,
      'reason': reason,
    });
    if (mounted) setState(() => _message =
        'تم حفظ السعر: $amount بوحدات العملة الصغرى من $currency' +
        (country.isEmpty ? ' (افتراضي).' : ' — $country.'));
  });

  Future<void> _saveCommissionRule() => _run(() async {
    final rawCreatorId = _commissionCreatorId.text.trim();
    final creatorId = rawCreatorId.isEmpty ? null : rawCreatorId;
    if (creatorId != null && !RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(creatorId)) {
      throw Exception('معرّف المدرس يجب أن يكون UUID صحيحاً أو يترك فارغاً كقاعدة عامة.');
    }
    final basisPoints = int.tryParse(_commissionBasisPoints.text.trim());
    if (basisPoints == null || basisPoints < 0 || basisPoints > 10000) {
      throw Exception('أدخل نسبة عمولة بين 0 و10000 نقطة أساس.');
    }
    await _post('/api/v1/admin/billing/commission-rules', {
      'creatorProfileId': creatorId,
      'countryCode': _commissionCountry.text.trim().isEmpty
          ? null : _commissionCountry.text.trim().toUpperCase(),
      'productType': _commissionProductType,
      'commissionBasisPoints': basisPoints,
    });
    if (mounted) setState(() => _message =
        'تم حفظ قاعدة العمولة: ${(basisPoints / 100).toStringAsFixed(2)}%');
  });

  Future<void> _saveSandboxProvider() => _run(() async {
    final country = _providerCountry.text.trim().toUpperCase();
    final currency = _providerCurrency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw Exception('رمز الدولة يجب أن يتكون من حرفين مثل SY أو TR.');
    }
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw Exception('رمز العملة يجب أن يتكون من ثلاثة أحرف مثل USD أو TRY.');
    }
    final result = await _post('/api/v1/admin/billing/providers', {
      'providerKey': 'sandbox',
      'countryCode': country.isEmpty ? null : country,
      'currencyCode': currency,
      'environment': 'sandbox',
      'status': _sandboxProviderStatus,
      'credentialsSecretReference': null,
      'capabilities': {
        'checkout': true,
        'refunds': true,
        'payouts': false,
        'mode': 'simulated_only',
      },
    });
    if (mounted) setState(() => _message =
        'تم حفظ إعداد sandbox للبلد ${country.isEmpty ? 'الافتراضي' : country} والعملة $currency. لا توجد حركة أموال حقيقية. الحالة: ${result['status']}');
  });

  Future<void> _createAcademy() => _run(() async {
    final result = await _post('/api/v1/admin/academies', {
      'id': _academyId.text.trim(),
      'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
      'stage': _stage,
      'registrationMode': _registrationMode,
    });
    if (mounted) setState(() {
      _message = 'تم إنشاء الأكاديمية ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createUser() => _run(() async {
    final result = await _post('/api/v1/admin/users', {
      'email': _userEmail.text.trim(),
      'password': _userPassword.text,
      'academyId': _userAcademy.text.trim(),
      'role': _membershipRole,
      'status': 'active',
    });
    if (mounted) setState(() => _message = 'تم إنشاء الحساب ${result['email']} بدور ${result['academyRole']}');
  });

  Future<void> _createCourse() => _run(() async {
    final id = _courseId.text.trim();
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': '', 'en': ''},
      'academic': {
        'stage': _stage,
        'gradeOrYear': null,
        'subjectId': id,
        'specialtyId': null,
        'qualificationLevel': null,
        'jurisdiction': null,
      },
      'delivery': {'mode': 'self_paced', 'liveProvider': null},
      'language': 'ar',
      'supportedLanguages': ['ar', 'en'],
      'levelRefs': [],
      'assessments': [],
      'instructorIds': [],
      'mediaPolicy': {'streamingOnly': true, 'allowDownload': false, 'watermark': true},
      'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
    });
    _courseVersion = result['contentVersion'] as int? ?? 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء الدورة ${result['id']} كمسودة خاصة';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Future<void> _createLevel() => _run(() async {
    final levelId = _levelId.text.trim();
    final result = await _post(
      '/api/v1/admin/academies/${_academyId.text.trim()}/courses/${_courseId.text.trim()}/levels',
      {
        'expectedCourseVersion': _courseVersion,
        'level': {
          'schemaVersion': '1.0.0',
          'documentType': 'level',
          'id': levelId,
          'courseId': _courseId.text.trim(),
          'title': {'ar': _levelTitleAr.text.trim(), 'en': _levelTitleEn.text.trim()},
          'description': {'ar': '', 'en': ''},
          'units': [
            {
              'id': '${levelId}-unit-01',
              'title': {'ar': 'الوحدة الأولى', 'en': 'Unit 1'},
              'order': 1000,
              'lessons': [],
            }
          ],
          'assessments': [],
          'liveSessions': [],
          'provenance': {'license': 'unknown', 'reviewStatus': 'needs_review'},
        },
      },
    );
    _courseVersion += 1;
    if (mounted) setState(() {
      _message = 'تم إنشاء المستوى ${result['id']}';
      _adminCatalogue = _loadAdminCatalogue();
    });
  });

  Widget _field(TextEditingController controller, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          obscureText: secret,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        ),
      );

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('إدارة الأكاديميات والمناهج')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _section('خطط اشتراك المنصة وأسعارها', [
                const Text(
                  'المدير العام وحده يستطيع إنشاء الخطط وتحديد أسعارها. تحفظ الأسعار بحسب البلد والعملة ومزود المتجر. استخدم أصغر وحدة للعملة (مثلاً 1000 = 10.00 في العملات ذات منزلتين عشريتين).',
                ),
                _field(_billingPlanKey, 'مفتاح الخطة (مثل learner_monthly)'),
                _field(_billingPlanNameAr, 'اسم الخطة بالعربية'),
                _field(_billingPlanNameEn, 'اسم الخطة بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _billingInterval,
                  decoration: const InputDecoration(labelText: 'دورية الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'monthly', child: Text('شهري')),
                    DropdownMenuItem(value: 'yearly', child: Text('سنوي')),
                    DropdownMenuItem(value: 'one_time', child: Text('دفعة واحدة')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingInterval = value ?? 'monthly'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _createBillingPlan,
                  icon: const Icon(Icons.add_card),
                  label: const Text('إنشاء خطة اشتراك'),
                ),
                _field(_billingPlanId, 'معرّف الخطة UUID (يُملأ بعد الإنشاء)'),
                _field(_billingPriceCountry, 'رمز البلد (اختياري — اتركه عاماً إن لزم)'),
                _field(_billingPriceCurrency, 'رمز العملة (3 أحرف)'),
                _field(_billingPriceAmountMinor, 'السعر بأصغر وحدة للعملة', keyboard: TextInputType.number),
                _field(_billingPriceReason, 'سبب إنشاء السعر أو تغييره'),
                DropdownButtonFormField<String>(
                  value: _billingPriceProvider,
                  decoration: const InputDecoration(labelText: 'قناة الفوترة'),
                  items: const [
                    DropdownMenuItem(value: 'web', child: Text('الويب')),
                    DropdownMenuItem(value: 'google_play', child: Text('Google Play')),
                    DropdownMenuItem(value: 'apple_app_store', child: Text('Apple App Store')),
                    DropdownMenuItem(value: 'local_provider', child: Text('مزود محلي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _billingPriceProvider = value ?? 'web'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveBillingPrice,
                  icon: const Icon(Icons.price_change_outlined),
                  label: const Text('حفظ سعر الخطة'),
                ),
              ]),
              _section('طلبات سحب المدرسين', [
                const Text('راجع طلبات السحب وحدث حالتها. لا تؤكد الدفع إلا بعد تنفيذ التحويل خارج المنصة.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const AdminPayoutReviewPage(),
                  )),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('مراجعة طلبات السحب'),
                ),
              ]),
              _section('السوق التعليمي: العمولات ومزود الدفع التجريبي', [
                const Text(
                  'اضبط عمولة المنصة حسب نوع المنتج والبلد أو المدرس. اترك البلد ومعرّف المدرس فارغين لتكوين قاعدة عامة. النسبة بالنقاط الأساسية: 1500 = 15%.',
                ),
                _field(_commissionCreatorId, 'معرّف مساحة المدرس (اختياري — UUID)'),
                _field(_commissionCountry, 'رمز الدولة (اختياري — حرفان مثل SY أو TR)'),
                DropdownButtonFormField<String>(
                  value: _commissionProductType,
                  decoration: const InputDecoration(labelText: 'نوع المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'course', child: Text('دورة')),
                    DropdownMenuItem(value: 'subscription', child: Text('اشتراك')),
                    DropdownMenuItem(value: 'live_session', child: Text('جلسة مباشرة')),
                    DropdownMenuItem(value: 'digital_resource', child: Text('مورد رقمي')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _commissionProductType = value ?? 'course'),
                ),
                const SizedBox(height: 12),
                _field(_commissionBasisPoints, 'العمولة بالنقاط الأساسية (0 إلى 10000)'),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveCommissionRule,
                  icon: const Icon(Icons.percent),
                  label: const Text('حفظ قاعدة العمولة'),
                ),
                const Divider(height: 28),
                const Text(
                  'تهيئة الدفع التجريبي فقط. هذا لا يفعّل أي مزود دفع حقيقي ولا ينفّذ تحويلات مالية.',
                ),
                _field(_providerCountry, 'رمز الدولة (اختياري)'),
                _field(_providerCurrency, 'رمز العملة (3 أحرف)'),
                DropdownButtonFormField<String>(
                  value: _sandboxProviderStatus,
                  decoration: const InputDecoration(labelText: 'حالة sandbox'),
                  items: const [
                    DropdownMenuItem(value: 'disabled', child: Text('معطّل')),
                    DropdownMenuItem(value: 'active', child: Text('مفعّل للاختبار المحاكى')),
                  ],
                  onChanged: _busy ? null : (value) =>
                      setState(() => _sandboxProviderStatus = value ?? 'disabled'),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _saveSandboxProvider,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('حفظ إعداد الدفع التجريبي'),
                ),
              ]),
              _section('طلبات المدرسين وصناع المحتوى', [
                const Text('راجع طلبات إنشاء مساحات المدرسين المستقلين وقنوات المحتوى قبل تفعيلها.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorWorkspaceReviewPage(),
                  )),
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('مراجعة طلبات مساحات المدرسين'),
                ),
              ]),
              _section('مراجعة الدورات والقوائم المستقلة', [
                const Text('راجع الدورات وقوائم YouTube التي أرسلها المدرسون وصناع المحتوى قبل نشرها للطلاب.'),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const CreatorContentReviewPage(),
                  )),
                  icon: const Icon(Icons.rate_review_outlined),
                  label: const Text('مراجعة الدورات والقوائم التعليمية'),
                ),
              ]),
              _section('المحتوى الحالي وإدارته', [
                FutureBuilder<Catalogue>(
                  future: _adminCatalogue,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Text('تعذر تحميل المحتوى: ${snapshot.error}');
                    }
                    final catalogue = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${catalogue.academies.length} أكاديمية • ${catalogue.courses.length} دورة'),
                        const SizedBox(height: 8),
                        for (final course in catalogue.courses)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.menu_book_outlined),
                            title: Text(_localizedText(course['title']) ?? course['id'].toString()),
                            subtitle: Text('${course['academyId']} • ${course['status']} • ${course['reviewStatus']}'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => CourseDetailPage(
                                academyId: course['academyId'].toString(),
                                courseId: course['id'].toString(),
                              ),
                            )),
                          ),
                      ],
                    );
                  },
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _adminCatalogue = _loadAdminCatalogue()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث الفهرس'),
                ),
              ]),
              _section('1. إنشاء أكاديمية', [
                _field(_academyId, 'معرّف الأكاديمية (مثال: languages)'),
                _field(_academyAr, 'اسم الأكاديمية بالعربية'),
                _field(_academyEn, 'اسم الأكاديمية بالإنجليزية'),
                DropdownButtonFormField<String>(
                  value: _stage,
                  decoration: const InputDecoration(labelText: 'المرحلة التعليمية'),
                  items: const [
                    DropdownMenuItem(value: 'basic', child: Text('التعليم الأساسي')),
                    DropdownMenuItem(value: 'secondary', child: Text('التعليم الثانوي')),
                    DropdownMenuItem(value: 'university', child: Text('التعليم الجامعي')),
                    DropdownMenuItem(value: 'professional', child: Text('الدورات المهنية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _stage = value ?? _stage),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _registrationMode,
                  decoration: const InputDecoration(labelText: 'سياسة التسجيل'),
                  items: const [
                    DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                    DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                    DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _registrationMode = value ?? 'approval'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createAcademy, child: const Text('إنشاء الأكاديمية')),
              ]),
              _section('2. إنشاء حساب وإسناده إلى أكاديمية', [
                _field(_userEmail, 'البريد الإلكتروني'),
                _field(_userPassword, 'كلمة مرور مؤقتة (12 محرفاً على الأقل)', secret: true),
                _field(_userAcademy, 'معرّف الأكاديمية'),
                DropdownButtonFormField<String>(
                  value: _membershipRole,
                  decoration: const InputDecoration(labelText: 'الدور داخل الأكاديمية'),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('طالب')),
                    DropdownMenuItem(value: 'instructor', child: Text('مدرب')),
                    DropdownMenuItem(value: 'academy_admin', child: Text('مدير أكاديمية')),
                  ],
                  onChanged: _busy ? null : (value) => setState(() => _membershipRole = value ?? _membershipRole),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createUser, child: const Text('إنشاء الحساب')),
              ]),
              _section('3. إنشاء دورة', [
                _field(_courseId, 'معرّف الدورة'),
                _field(_courseTitleAr, 'اسم الدورة بالعربية'),
                _field(_courseTitleEn, 'اسم الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                Text('إصدار الدورة المتوقع: $_courseVersion'),
                const SizedBox(height: 12),
                FilledButton(onPressed: _busy ? null : _createLevel, child: const Text('إنشاء المستوى')),
              ]),
              if (_busy) const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              if (_message != null)
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(_message!),
                )),
            ],
          ),
        ),
      );
}



class _LearningMetric extends StatelessWidget {
  const _LearningMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: Theme.of(context).textTheme.titleMedium),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      );
}

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({super.key});

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  Map<String, String> _courseTitles = {};
  String? _certificateRequestingFor;
  late Future<List<Map<String, dynamic>>> _certificates;
  bool _recommendationsLoading = false;
  bool _recommendationsLoaded = false;
  List<Map<String, dynamic>> _recommendations = [];
  String? _recommendationError;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) return const [];
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل شهاداتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الشهادات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة قائمة الدورات غير صحيحة');
    final enrollments = decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        titles[key] = _localizedText(course['title']) ?? course['id'].toString();
      }
      if (mounted) setState(() => _courseTitles = titles);
    } catch (_) {
      // Progress remains available even if the public catalogue is temporarily offline.
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    final refreshed = _loadEnrollments();
    final refreshedCertificates = _loadCertificates();
    setState(() {
      _enrollments = refreshed;
      _certificates = refreshedCertificates;
    });
    await Future.wait([refreshed, refreshedCertificates]);
  }

  Future<void> _openCertificate(Map<String, dynamic> certificate) async {
    final number = certificate['certificateNumber']?.toString();
    if (number == null || number.isEmpty || certificate['status'] != 'issued') return;

    final uri = buildCertificatePageUri(
      apiUrl: apiBaseUrl,
      certificateNumber: number,
      pageUrl: certificatePageBaseUrl,
    );
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من نشر certificate.html بجانب واجهة المنصة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة. تحقق من إعدادات المتصفح.')),
        );
      }
    }
  }

  Future<void> _requestCertificate(Map<String, dynamic> enrollment) async {
    final enrollmentId = enrollment['enrollmentId']?.toString();
    final academyId = enrollment['academyId']?.toString();
    final courseId = enrollment['courseId']?.toString();
    if (enrollmentId == null || academyId == null || courseId == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    setState(() => _certificateRequestingFor = enrollmentId);
    try {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/certificate',
      ).replace(queryParameters: {'academyId': academyId, 'courseId': courseId});
      final response = await http.post(uri, headers: {
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString()
            : null;
        final message = switch (code) {
          'course_not_completed' => 'أكمل جميع الدروس المنشورة في الدورة أولاً.',
          'course_has_no_published_lessons' => 'لا توجد دروس منشورة مؤهلة لإصدار شهادة.',
          'course_has_no_published_levels' => 'لا توجد مستويات منشورة في هذه الدورة.',
          'published_level_unavailable' => 'تعذر التحقق من أحد مستويات الدورة المنشورة.',
          'certificate_revoked' => 'هذه الشهادة ملغاة. يرجى التواصل مع إدارة الأكاديمية.',
          _ => 'تعذر إصدار الشهادة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final certificate = Map<String, dynamic>.from(decoded);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.workspace_premium_outlined, size: 42),
          title: const Text('شهادة إتمام الدورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تم التحقق من إكمال جميع الدروس المنشورة.'),
              const SizedBox(height: 12),
              const Text('رقم الشهادة'),
              SelectableText(
                certificate['certificateNumber']?.toString() ?? '-',
                style: Theme.of(dialogContext).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('تاريخ الإصدار: ${_formatLearningActivity(certificate['issuedAt'].toString())}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
      if (mounted) {
        try {
          await _refresh();
        } catch (_) {
          // Certificate issuance succeeded; a dashboard refresh can be retried separately.
        }
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _certificateRequestingFor = null);
    }
  }

  Future<void> _requestCourseRecommendations() async {
    final goalController = TextEditingController();
    final interestsController = TextEditingController();
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتشف دورات تناسب هدفك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: goalController,
              autofocus: true,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'ما الذي تريد تعلمه؟',
                hintText: 'مثال: تعلم تطوير تطبيقات الهاتف',
                helperText: 'لا تكتب اسمك أو بريدك أو أي معلومات شخصية.',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: interestsController,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'اهتمامات إضافية (اختياري)',
                hintText: 'برمجة، تصميم، قواعد بيانات',
              helperText: 'اكتب موضوعات تعليمية فقط، دون بيانات شخصية.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final goal = goalController.text.trim();
              if (goal.length >= 2) {
                Navigator.of(dialogContext).pop({
                  'goal': goal,
                  'interests': interestsController.text.trim(),
                });
              }
            },
            child: const Text('ابحث عن دورات'),
          ),
        ],
      ),
    );
    goalController.dispose();
    interestsController.dispose();
    if (request == null || !mounted) return;

    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتهت جلسة الدخول. سجّل الدخول مجدداً.')),
      );
      return;
    }

    final interests = (request['interests'] ?? '')
        .split(RegExp(r'[,،;；]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty && value.length <= 100)
        .take(20)
        .toList();

    setState(() {
      _recommendationsLoading = true;
      _recommendationError = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/recommendations/courses'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode({
          'goal': request['goal'],
          'interests': interests,
          'learnerLevel': 'unknown',
          'locale': 'ar',
        }),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        final message = switch (response.statusCode) {
          429 => 'وصلت إلى حد طلبات الاقتراح. حاول بعد دقيقة.',
          503 => 'خدمة الاقتراحات غير مفعّلة حالياً.',
          _ => 'تعذر الحصول على الاقتراحات (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['recommendations'] is! List) {
        throw const FormatException('صيغة اقتراحات الدورات غير صحيحة');
      }
      final recommendations = (decoded['recommendations'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (mounted) {
        setState(() {
          _recommendations = recommendations;
          _recommendationsLoaded = true;
          _recommendationError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _recommendations = [];
          _recommendationsLoaded = false;
          _recommendationError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _recommendationsLoading = false);
    }
  }

  String _enrollmentStatusLabel(String? status) => switch (status) {
    'active' => 'نشطة',
    'completed' => 'مكتملة',
    'pending' => 'بانتظار الموافقة',
    'cancelled' => 'ملغاة',
    'expired' => 'منتهية',
    _ => status ?? 'غير محددة',
  };

  String _formatLearningActivity(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final local = parsed.toLocal();
    final date = '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
    final time = '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
    return '$date • $time';
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعلمي ودوراتي'),
            actions: [
              IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _enrollments,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(snapshot.error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final items = [...(snapshot.data ?? const <Map<String, dynamic>>[])];
              items.sort((a, b) {
                final aDate = DateTime.tryParse(a['lastActivityAt']?.toString() ?? '');
                final bDate = DateTime.tryParse(b['lastActivityAt']?.toString() ?? '');
                return (bDate ?? DateTime.fromMillisecondsSinceEpoch(0))
                    .compareTo(aDate ?? DateTime.fromMillisecondsSinceEpoch(0));
              });
              final completedCourses = items.where((item) => item['status'] == 'completed').length;
              final totalTracked = items.fold<int>(0, (sum, item) =>
                  sum + ((item['trackedLessons'] as num?)?.toInt() ?? 0));
              final totalCompleted = items.fold<int>(0, (sum, item) =>
                  sum + ((item['completedLessons'] as num?)?.toInt() ?? 0));
              final overallProgress = calculateWeightedLearningProgress(items);
              return RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView.separated(
                  padding: const EdgeInsets.all(20),
                  itemCount: items.length + (items.isEmpty ? 4 : 3),
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('ملخص رحلتك التعليمية',
                                  style: Theme.of(context).textTheme.titleLarge),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 20,
                                runSpacing: 12,
                                children: [
                                  _LearningMetric(label: 'الدورات', value: '${items.length}', icon: Icons.menu_book_outlined),
                                  _LearningMetric(label: 'شهادات صادرة', value: '${completedCourses}', icon: Icons.verified_outlined),
                                  _LearningMetric(label: 'الدروس المكتملة', value: '${totalCompleted} / ${totalTracked}', icon: Icons.task_alt_outlined),
                                  _LearningMetric(label: 'متوسط التقدم', value: '${overallProgress.toStringAsFixed(0)}%', icon: Icons.trending_up),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    if (index == 1) {
                      return FutureBuilder<List<Map<String, dynamic>>>(
                        future: _certificates,
                        builder: (context, certificateSnapshot) {
                          if (certificateSnapshot.hasError) {
                            return Card(child: ListTile(
                              leading: const Icon(Icons.workspace_premium_outlined),
                              title: const Text('شهاداتي'),
                              subtitle: Text(certificateSnapshot.error.toString()),
                              trailing: IconButton(
                                tooltip: 'إعادة تحميل الشهادات',
                                onPressed: () => setState(() => _certificates = _loadCertificates()),
                                icon: const Icon(Icons.refresh),
                              ),
                            ));
                          }
                          final certificates = certificateSnapshot.data ?? const [];
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
                                  const SizedBox(height: 8),
                                  if (certificateSnapshot.connectionState == ConnectionState.waiting)
                                    const LinearProgressIndicator()
                                  else if (certificates.isEmpty)
                                    const Text('ستظهر هنا شهادات الدورات التي أكملتها وأُصدرت لك.')
                                  else
                                    ...certificates.map((certificate) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: Icon(certificate['status'] == 'issued'
                                          ? Icons.verified_outlined : Icons.gpp_bad_outlined),
                                      title: SelectableText(certificate['certificateNumber']?.toString() ?? '-'),
                                      subtitle: Text('الدورة: ${_courseTitles['${certificate['academyId']}:${certificate['courseId']}'] ?? certificate['courseId']} • ${_formatLearningActivity(certificate['issuedAt']?.toString() ?? '')}'),
                                      trailing: certificate['status'] == 'issued'
                                          ? IconButton(
                                              tooltip: 'عرض الشهادة وطباعتها',
                                              onPressed: () => _openCertificate(certificate),
                                              icon: const Icon(Icons.open_in_new),
                                            )
                                          : const Text('ملغاة'),
                                    )),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    }
                    if (index == 2) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.auto_awesome_outlined),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'اقتراحات تناسب أهدافك',
                                      style: Theme.of(context).textTheme.titleLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'طلب اقتراحات جديدة',
                                    onPressed: _recommendationsLoading
                                        ? null
                                        : _requestCourseRecommendations,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text('اكتب هدفك التعليمي لنرتب لك الدورات المنشورة والمعتمدة الأقرب إليه.'),
                              const SizedBox(height: 12),
                              FilledButton.icon(
                                onPressed: _recommendationsLoading
                                    ? null
                                    : _requestCourseRecommendations,
                                icon: _recommendationsLoading
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.lightbulb_outline),
                                label: Text(_recommendationsLoading
                                    ? 'جارٍ البحث...'
                                    : 'اقترح لي دورات'),
                              ),
                              if (_recommendationError != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  _recommendationError!,
                                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                                ),
                              ],
                              if (_recommendations.isNotEmpty) ...[
                                const Divider(height: 24),
                                ..._recommendations.map((recommendation) {
                                  final academyId = recommendation['academyId']?.toString() ?? '';
                                  final courseId = recommendation['courseId']?.toString() ?? '';
                                  final title = _courseTitles['$academyId:$courseId'] ?? courseId;
                                  final score = (recommendation['score'] as num?)?.toInt() ?? 0;
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
                                    title: Text(title),
                                    subtitle: Text(recommendation['rationale']?.toString() ?? ''),
                                    trailing: Text('$score%'),
                                    onTap: academyId.isEmpty || courseId.isEmpty
                                        ? null
                                        : () => Navigator.of(context).push(MaterialPageRoute<void>(
                                              builder: (_) => CourseDetailPage(
                                                academyId: academyId,
                                                courseId: courseId,
                                              ),
                                            )),
                                  );
                                }),
                              ] else if (!_recommendationsLoading && _recommendationError == null) ...[
                                const SizedBox(height: 8),
                                Text(_recommendationsLoaded
                                    ? 'لا توجد دورات عامة منشورة ومعتمدة مناسبة في الفهرس حالياً.'
                                    : 'ستظهر الاقتراحات هنا بعد طلبها.'),
                              ],
                            ],
                          ),
                        ),
                      );
                    }
                    if (items.isEmpty) {
                      return const Card(child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('لم تسجل في أي دورة بعد. تصفح الأكاديميات لاختيار دورتك الأولى.'),
                      ));
                    }
                    final item = items[index - 3];
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final completed = item['completedLessons'] ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _courseTitles['${item['academyId']}:${item['courseId']}']
                                  ?? item['courseId']?.toString()
                                  ?? 'دورة تعليمية',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text('الأكاديمية: ${item['academyId'] ?? '-'}'),
                            Text('الحالة: ${_enrollmentStatusLabel(item['status']?.toString())}'),
                            if (item['lastActivityAt'] != null)
                              Text(
                                'آخر نشاط: ${_formatLearningActivity(item['lastActivityAt'].toString())}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (progress / 100).clamp(0.0, 1.0),
                                      minHeight: 9,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text('${progress.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('الدروس المكتملة: $completed من $tracked درساً تم تتبعه'),
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                builder: (_) => CourseDetailPage(
                                  academyId: item['academyId'].toString(),
                                  courseId: item['courseId'].toString(),
                                ),
                              )),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('متابعة التعلم'),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? null
                                  : () => _requestCertificate(item),
                              icon: _certificateRequestingFor == item['enrollmentId']?.toString()
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.workspace_premium_outlined),
                              label: const Text('طلب شهادة الإتمام'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
}
),'');
    final courseId=id.isEmpty?'course_'+DateTime.now().microsecondsSinceEpoch.toString():id;
    final document={
      'schemaVersion':'1.0.0','documentType':'course','id':courseId,
      'slug':courseId.replaceAll('_','-'),
      'title':{'ar':title,'en':title},
      'description':{'ar':_courseDescription.text.trim(),'en':_courseDescription.text.trim()},
      'academic':{'stage':'professional','gradeOrYear':null,'subjectId':courseId,
        'specialtyId':null,'qualificationLevel':null,'jurisdiction':null},
      'delivery':{'mode':'self_paced','liveProvider':null},
      'status':'draft','visibility':'private','language':'ar',
      'supportedLanguages':['ar','en'],'levelRefs':[],'assessments':[],
      'instructorIds':[],'mediaPolicy':{'streamingOnly':true,'allowDownload':false,'watermark':true},
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
      'contentVersion':1,
    };
    await _request('POST','/api/v1/creator/courses',body:{'courseDocument':document},accepted:{201});
    _courseTitle.clear();_courseDescription.clear();
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _loadLevels(String courseId) async {
    final result=await _request('GET','/api/v1/creator/courses/$courseId/levels');
    if(mounted)setState(()=>_levels=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _createLevel()=>_perform(() async {
    final courseId=_selectedCourseId;
    if(courseId==null)throw Exception('اختر دورة أولاً.');
    final title=_levelTitle.text.trim();
    if(title.length<2)throw Exception('أدخل عنواناً صحيحاً للمستوى.');
    final levelId='level_'+DateTime.now().microsecondsSinceEpoch.toString();
    final document={
      'schemaVersion':'1.0.0','documentType':'level','id':levelId,'courseId':courseId,
      'title':{'ar':title,'en':title},
      'description':{'ar':'','en':''},
      'units':[{'id':'unit_01','title':{'ar':'الوحدة الأولى','en':'Unit 1'},'order':0,'lessons':[]}],
      'assessments':[],'liveSessions':[],
      'provenance':{'license':'unknown','reviewStatus':'needs_review'},
    };
    await _request('POST','/api/v1/creator/courses/$courseId/levels',body:{'levelDocument':document},accepted:{201});
    _levelTitle.clear();await _loadLevels(courseId);
  });
  Future<void> _createLesson()=>_perform(() async {
    final courseId=_selectedCourseId, levelId=_selectedLevelId;
    if(courseId==null||levelId==null)throw Exception('اختر دورة ومستوى أولاً.');
    final selected=_levels.firstWhere((level)=>level['id'].toString()==levelId);
    final expectedVersion=(selected['version'] as num?)?.toInt()??1;
    final document=Map<String,dynamic>.from(jsonDecode(jsonEncode(selected)) as Map);
    final units=(document['units'] as List? ?? []);
    if(units.isEmpty)throw Exception('أضف وحدة إلى المستوى أولاً.');
    final unit=Map<String,dynamic>.from(units.first as Map);
    final lessons=(unit['lessons'] as List? ?? []).toList();
    final title=_lessonTitle.text.trim(), body=_lessonBody.text.trim();
    if(title.length<2||body.isEmpty)throw Exception('أدخل عنوان الدرس ومحتواه.');
    lessons.add({
      'id':'lesson_'+DateTime.now().microsecondsSinceEpoch.toString(),
      'title':{'ar':title,'en':title},
      'order':lessons.length*1000,
      'status':'draft','contentVersion':1,
      'content':{'blocks':[{'type':'text','text':{'ar':body,'en':body}}]},
    });
    unit['lessons']=lessons;
    units[0]=unit;
    document['units']=units;
    await _request('PUT','/api/v1/creator/courses/$courseId/levels/$levelId',
      body:{'expectedVersion':expectedVersion,'levelDocument':document},accepted:{200});
    _lessonTitle.clear();_lessonBody.clear();await _loadLevels(courseId);
  });
  Future<void> _submitCourse(Map<String,dynamic> course)=>_perform(() async {
    await _request('POST','/api/v1/creator/courses/'+course['id'].toString()+'/submit',body:{},accepted:{200});
    final result=await _request('GET','/api/v1/creator/courses');
    if(mounted)setState(()=>_courses=(result['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _linkChannel()=>_perform(() async {
    await _request('POST','/api/v1/creator/channels/youtube',body:{
      'externalChannelId':_channelId.text.trim(),'channelTitle':_channelTitle.text.trim(),
      'channelUrl':_channelUrl.text.trim()},accepted:{201});
    _channelId.clear();_channelTitle.clear();_channelUrl.clear();
    final r=await _request('GET','/api/v1/creator/channels');
    if(mounted)setState(()=>_channels=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Future<void> _createPlaylist()=>_perform(() async {
    final created=await _request('POST','/api/v1/creator/playlists',body:{
      'title':_playlistTitle.text.trim(),'description':_playlistDescription.text.trim(),
      'sourceUrl':_playlistUrl.text.trim()},accepted:{201});
    _playlistTitle.clear();_playlistDescription.clear();_playlistUrl.clear();
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState((){
      _playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList();
      _selectedPlaylistId=created['id']?.toString();_playlistItems=[];
    });
  });
  Future<void> _loadItems(String id) async {
    final r=await _request('GET','/api/v1/creator/playlists/$id/items');
    if(mounted)setState(()=>_playlistItems=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  }
  Future<void> _addVideo()=>_perform(() async {
    final id=_selectedPlaylistId;if(id==null)return;
    await _request('POST','/api/v1/creator/playlists/$id/items',body:{
      'videoUrl':_videoUrl.text.trim(),'title':_videoTitle.text.trim(),
      'description':_videoDescription.text.trim()},accepted:{201});
    _videoUrl.clear();_videoTitle.clear();_videoDescription.clear();await _loadItems(id);
  });
  Future<void> _moveItem(int index, int delta) => _perform(() async {
    final id=_selectedPlaylistId;
    if(id==null)return;
    final target=index+delta;
    if(target<0||target>=_playlistItems.length)return;
    final reordered=List<Map<String,dynamic>>.from(_playlistItems);
    final moved=reordered.removeAt(index);
    reordered.insert(target,moved);
    await _request('PUT','/api/v1/creator/playlists/$id/items/order',body:{
      'itemIds':reordered.map((item)=>item['id'].toString()).toList()
    },accepted:{204});
    await _loadItems(id);
  });
  Future<void> _submit(Map<String,dynamic> p)=>_perform(() async {
    await _request('POST','/api/v1/creator/playlists/'+p['id'].toString()+'/submit',body:{},accepted:{200});
    final r=await _request('GET','/api/v1/creator/playlists');
    if(mounted)setState(()=>_playlists=(r['_data'] as List? ?? const []).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList());
  });
  Widget _field(TextEditingController c,String label,{String? hint})=>Padding(
    padding:const EdgeInsets.only(bottom:10),
    child:TextField(controller:c,decoration:InputDecoration(labelText:label,hintText:hint,border:const OutlineInputBorder())));
  @override Widget build(BuildContext context)=>Directionality(
    textDirection:TextDirection.rtl,
    child:Scaffold(
      appBar:AppBar(title:const Text('مساحة المدرس وصانع المحتوى'),
        actions:[IconButton(onPressed:_busy?null:_reload,icon:const Icon(Icons.refresh))]),
      body:ListView(padding:const EdgeInsets.all(20),children:[
        if(_error!=null)Card(color:Theme.of(context).colorScheme.errorContainer,
          child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!))),
        if(_busy)const LinearProgressIndicator(),
        if(_workspace==null)...[
          const Text('الخطوة الأولى: إنشاء ملفك التعريفي كمدرس أو صانع محتوى.'),
          _field(_educatorName,'الاسم الذي سيظهر للطلاب'),
          _field(_educatorBio,'نبذة تعريفية'),
          FilledButton.icon(onPressed:_busy?null:_saveEducatorProfile,
            icon:const Icon(Icons.person_add_alt_1),label:const Text('حفظ الملف التعريفي')),
          const Divider(height:28),
          const Text('الخطوة الثانية: إنشاء مساحتك المستقلة بعد حفظ الملف التعريفي.'),
          const SizedBox(height:12),_field(_slug,'اسم الرابط العام',hint:'instructor-name'),
          FilledButton.icon(onPressed:_busy?null:_createWorkspace,
            icon:const Icon(Icons.add_business_outlined),label:const Text('إنشاء مساحة المدرس')),
        ]else...[
          Card(child:ListTile(leading:const Icon(Icons.storefront_outlined),
            title:Text(_workspace!['publicSlug']?.toString()??'مساحة صانع المحتوى'),
            subtitle:Text('الحالة: '+(_workspace!['status']?.toString()??'—')))),
          const SizedBox(height:16),
          Text('قنوات YouTube المرتبطة',style:Theme.of(context).textTheme.titleLarge),
          if(_channels.isEmpty)const Text('لم تربط قناة بعد.'),
          for(final ch in _channels)Card(child:ListTile(
            leading:const Icon(Icons.smart_display_outlined),
            title:Text(ch['channelTitle']?.toString()??'قناة YouTube'),
            subtitle:Text(ch['channelUrl']?.toString()??''))),
          _field(_channelTitle,'اسم القناة'),_field(_channelId,'معرّف القناة على YouTube'),
          _field(_channelUrl,'رابط القناة',hint:'https://www.youtube.com/@yourchannel'),
          FilledButton.icon(onPressed:_busy?null:_linkChannel,
            icon:const Icon(Icons.link),label:const Text('ربط قناة YouTube')),
          const Divider(height:32),
          Text('قوائم الدروس التعليمية',style:Theme.of(context).textTheme.titleLarge),
          _field(_playlistTitle,'عنوان قائمة الدروس'),_field(_playlistDescription,'وصف القائمة'),
          _field(_playlistUrl,'رابط قائمة YouTube',hint:'https://www.youtube.com/playlist?list=...'),
          FilledButton.icon(onPressed:_busy?null:_createPlaylist,
            icon:const Icon(Icons.playlist_add),label:const Text('إضافة قائمة دروس')),
          if(_playlists.isEmpty)const Text('لم تضف أي قائمة بعد.'),
          for(final p in _playlists)Card(child:ListTile(
            selected:p['id']?.toString()==_selectedPlaylistId,
            leading:const Icon(Icons.video_library_outlined),
            title:Text(p['title']?.toString()??'قائمة تعليمية'),
            subtitle:Text((p['status']?.toString()??'draft')+' • '+(p['verificationStatus']?.toString()??'unverified')),
            onTap:_busy?null:()async{setState(()=>_selectedPlaylistId=p['id'].toString());await _loadItems(p['id'].toString());},
            trailing:p['status']=='draft'?IconButton(tooltip:'إرسال للمراجعة',
              onPressed:_busy?null:()=>_submit(p),icon:const Icon(Icons.send_outlined)):const Icon(Icons.lock_outline))),
          if(_selectedPlaylistId!=null)...[
            const Divider(height:32),
            Text('محتوى القائمة المختارة',style:Theme.of(context).textTheme.titleLarge),
            if(_playlistItems.isEmpty)const Text('أضف روابط الفيديوهات التعليمية إلى هذه القائمة.'),
            for(var index=0;index<_playlistItems.length;index++)
              ListTile(
                leading:const Icon(Icons.play_circle_outline),
                title:Text(_playlistItems[index]['title']?.toString()??'درس فيديو'),
                subtitle:Text(_playlistItems[index]['canonicalUrl']?.toString()??''),
                trailing:Wrap(mainAxisSize:MainAxisSize.min,children:[
                  IconButton(tooltip:'تحريك لأعلى',onPressed:_busy||index==0?null:()=>_moveItem(index,-1),icon:const Icon(Icons.arrow_upward)),
                  IconButton(tooltip:'تحريك لأسفل',onPressed:_busy||index==_playlistItems.length-1?null:()=>_moveItem(index,1),icon:const Icon(Icons.arrow_downward)),
                ]),
                onTap:(){final uri=Uri.tryParse(_playlistItems[index]['canonicalUrl']?.toString()??'');if(uri!=null)launchUrl(uri,mode:LaunchMode.externalApplication);}),
            _field(_videoTitle,'عنوان الفيديو'),_field(_videoUrl,'رابط فيديو YouTube'),
            _field(_videoDescription,'وصف الفيديو'),
            FilledButton.icon(onPressed:_busy?null:_addVideo,
              icon:const Icon(Icons.add_link),label:const Text('إضافة فيديو إلى القائمة')),
          ],
        ],
      ]),
    ));
}

