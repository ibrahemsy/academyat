import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';

const _configuredApiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: '',
);

String resolveApiBaseUrl({
  required bool isWeb,
  required TargetPlatform platform,
  String configured = '',
  bool requireHttps = kReleaseMode,
}) {
  var override = configured.trim();
  if (override.isNotEmpty) {
    while (override.endsWith('/')) {
      override = override.substring(0, override.length - 1);
    }
    final parsed = Uri.tryParse(override);
    final scheme = parsed?.scheme.toLowerCase();
    if (parsed == null ||
        !parsed.hasScheme ||
        parsed.host.isEmpty ||
        (scheme != 'http' && scheme != 'https') ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw ArgumentError.value(
        configured,
        'configured',
        'API URL must be an absolute HTTP(S) URL without credentials, query, or fragment.',
      );
    }
    if (requireHttps && scheme != 'https') {
      throw ArgumentError.value(
        configured,
        'configured',
        'Release builds require an HTTPS API URL.',
      );
    }
    return override;
  }
  if (requireHttps) {
    throw StateError(
      'Release builds require --dart-define=ACADEMIYAT_API_URL=https://your-api-host',
    );
  }
  if (isWeb || platform != TargetPlatform.android) {
    return 'http://localhost:8080';
  }
  // Android emulator reaches the host computer through 10.0.2.2.
  return 'http://10.0.2.2:8080';
}

final apiBaseUrl = resolveApiBaseUrl(
  isWeb: kIsWeb,
  platform: defaultTargetPlatform,
  configured: _configuredApiBaseUrl,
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
  final normalizedApi = apiUrl.trim().replaceFirst(RegExp(r'/+$'), '');
  final apiUri = Uri.tryParse(normalizedApi);
  if (apiUri == null ||
      !apiUri.hasScheme ||
      apiUri.host.isEmpty ||
      !{'http', 'https'}.contains(apiUri.scheme.toLowerCase()) ||
      apiUri.userInfo.isNotEmpty ||
      apiUri.hasQuery ||
      apiUri.hasFragment) {
    throw ArgumentError.value(
      apiUrl,
      'apiUrl',
      'API URL must be an absolute HTTP(S) URL without credentials, query, or fragment.',
    );
  }

  final code = certificateNumber.trim();
  if (code.isEmpty) {
    throw ArgumentError.value(
      certificateNumber,
      'certificateNumber',
      'Certificate number must not be empty.',
    );
  }

  final configuredPage = pageUrl?.trim() ?? '';
  var apiDirectoryPath = apiUri.path;
  while (apiDirectoryPath.endsWith('/')) {
    apiDirectoryPath = apiDirectoryPath.substring(0, apiDirectoryPath.length - 1);
  }
  final apiDirectory = apiUri.replace(path: apiDirectoryPath + '/');
  final targetUri = configuredPage.isEmpty
      ? apiDirectory.resolve('certificate.html')
      : Uri.tryParse(configuredPage);
  if (targetUri == null ||
      !targetUri.hasScheme ||
      targetUri.host.isEmpty ||
      !{'http', 'https'}.contains(targetUri.scheme.toLowerCase()) ||
      targetUri.userInfo.isNotEmpty) {
    throw ArgumentError.value(
      pageUrl,
      'pageUrl',
      'Certificate page URL must be an absolute HTTP(S) URL.',
    );
  }

  return targetUri.replace(queryParameters: {
    ...targetUri.queryParameters,
    'api': normalizedApi,
    'code': code,
  });
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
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
      if (!mounted) return;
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
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
      final mediaResponse = body as Map;
      final streamUrl = mediaResponse['streamUrl'].toString();
      if (kind == 'video') {
        // Keep the short-lived media capability out of the URL. The native
        // video request sends the dedicated media token as an Authorization header.
        final mediaToken = mediaResponse['mediaAccessToken']?.toString();
        if (mediaToken == null || mediaToken.isEmpty) {
          throw Exception('استجابة الوصول إلى الفيديو غير مكتملة');
        }
        if (mounted) await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VideoPlayerPage(
            title: 'فيديو الدورة',
            streamUrl: streamUrl,
            accessToken: mediaToken,
          ),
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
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
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty) ...[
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
    if (!mounted) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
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
    return [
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = kind == 'video' ? 'تم رفع الفيديو وربطه بالمحتوى' : 'تم رفع PDF وربطه بالمحتوى';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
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
      if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (request == null || !mounted) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted || token == null) {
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
      if (!mounted) return;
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
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: SelectableText(
                                            _localizedText(block['text']) ??
                                            block['code']?.toString() ??
                                            block['type']?.toString() ?? '',
                                          ),
                                        ),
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
                                        ],
                                      ),
                                    if (_canEditContent)
                                      OutlinedButton.icon(
                                        onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                        icon: const Icon(Icons.edit_outlined),
                                        label: const Text('تحرير الدرس'),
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
    _controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.streamUrl),
      httpHeaders: widget.accessToken == null
          ? const {}
          : {'Authorization': 'Bearer ${widget.accessToken}'},
    );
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

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
), '');
  final apiUri = Uri.tryParse(normalizedApi);
  if (apiUri == null ||
      !apiUri.hasScheme ||
      apiUri.host.isEmpty ||
      !const {'http', 'https'}.contains(apiUri.scheme.toLowerCase()) ||
      apiUri.userInfo.isNotEmpty ||
      apiUri.hasQuery ||
      apiUri.hasFragment) {
    throw ArgumentError.value(apiUrl, 'apiUrl', 'A valid absolute HTTP(S) API URL is required.');
  }
  if (certificateNumber.trim().isEmpty) {
    throw ArgumentError.value(certificateNumber, 'certificateNumber', 'Certificate number is required.');
  }
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? '$normalizedApi/certificate.html'
      : configuredPage;
  final pageUri = Uri.tryParse(page);
  if (pageUri == null ||
      !pageUri.hasScheme ||
      pageUri.host.isEmpty ||
      !const {'http', 'https'}.contains(pageUri.scheme.toLowerCase()) ||
      pageUri.userInfo.isNotEmpty ||
      pageUri.hasFragment) {
    throw ArgumentError.value(pageUrl, 'pageUrl', 'Certificate page must be an absolute HTTP(S) URL without credentials or fragment.');
  }
  return pageUri.replace(queryParameters: {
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
      if (!mounted) return;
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
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
      if (kind == 'video') {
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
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
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty) ...[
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
    if (!mounted) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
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
    return [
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = kind == 'video' ? 'تم رفع الفيديو وربطه بالمحتوى' : 'تم رفع PDF وربطه بالمحتوى';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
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
      if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (request == null || !mounted) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted || token == null) {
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
      if (!mounted) return;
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
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: SelectableText(
                                            _localizedText(block['text']) ??
                                            block['code']?.toString() ??
                                            block['type']?.toString() ?? '',
                                          ),
                                        ),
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
                                        ],
                                      ),
                                    if (_canEditContent)
                                      OutlinedButton.icon(
                                        onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                        icon: const Icon(Icons.edit_outlined),
                                        label: const Text('تحرير الدرس'),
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

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
), '')}/',
  );
  final targetUri = configuredPage.isEmpty
      ? apiDirectory.resolve('certificate.html')
      : Uri.tryParse(configuredPage);
  if (targetUri == null ||
      !targetUri.hasScheme ||
      targetUri.host.isEmpty ||
      !{'http', 'https'}.contains(targetUri.scheme.toLowerCase()) ||
      targetUri.userInfo.isNotEmpty) {
    throw ArgumentError.value(
      pageUrl,
      'pageUrl',
      'Certificate page URL must be an absolute HTTP(S) URL.',
    );
  }

  return targetUri.replace(queryParameters: {
    ...targetUri.queryParameters,
    'api': normalizedApi,
    'code': code,
  });
}

double lessonPlaybackPercent(Duration position, Duration duration, {bool completed = false}) {
  if (completed) return 100;
  if (duration <= Duration.zero) return 0;
  return (position.inMilliseconds * 100 / duration.inMilliseconds)
      .clamp(0.0, 99.9).toDouble();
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
      if (!mounted) return;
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
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
      if (kind == 'video') {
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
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
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty) ...[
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
    if (!mounted) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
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
    return [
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = kind == 'video' ? 'تم رفع الفيديو وربطه بالمحتوى' : 'تم رفع PDF وربطه بالمحتوى';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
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
      if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (request == null || !mounted) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted || token == null) {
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
      if (!mounted) return;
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
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: SelectableText(
                                            _localizedText(block['text']) ??
                                            block['code']?.toString() ??
                                            block['type']?.toString() ?? '',
                                          ),
                                        ),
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
                                        ],
                                      ),
                                    if (_canEditContent)
                                      OutlinedButton.icon(
                                        onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                        icon: const Icon(Icons.edit_outlined),
                                        label: const Text('تحرير الدرس'),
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

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
), '');
  final apiUri = Uri.tryParse(normalizedApi);
  if (apiUri == null ||
      !apiUri.hasScheme ||
      apiUri.host.isEmpty ||
      !const {'http', 'https'}.contains(apiUri.scheme.toLowerCase()) ||
      apiUri.userInfo.isNotEmpty ||
      apiUri.hasQuery ||
      apiUri.hasFragment) {
    throw ArgumentError.value(apiUrl, 'apiUrl', 'A valid absolute HTTP(S) API URL is required.');
  }
  if (certificateNumber.trim().isEmpty) {
    throw ArgumentError.value(certificateNumber, 'certificateNumber', 'Certificate number is required.');
  }
  final configuredPage = (pageUrl ?? '').trim();
  final page = configuredPage.isEmpty
      ? '$normalizedApi/certificate.html'
      : configuredPage;
  final pageUri = Uri.tryParse(page);
  if (pageUri == null ||
      !pageUri.hasScheme ||
      pageUri.host.isEmpty ||
      !const {'http', 'https'}.contains(pageUri.scheme.toLowerCase()) ||
      pageUri.userInfo.isNotEmpty ||
      pageUri.hasFragment) {
    throw ArgumentError.value(pageUrl, 'pageUrl', 'Certificate page must be an absolute HTTP(S) URL without credentials or fragment.');
  }
  return pageUri.replace(queryParameters: {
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
      if (!mounted) return;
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
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
      if (kind == 'video') {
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _courseEditorMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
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
                                    if (_canViewPrivate || courseVideos.isNotEmpty || coursePdfs.isNotEmpty) ...[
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
    if (!mounted) {
      titleAr.dispose(); titleEn.dispose(); meetingUrl.dispose(); startsAt.dispose(); endsAt.dispose();
      return;
    }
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
    return [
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
      withReadStream: true,
      withData: false,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.single;
    final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
    final contentType = extension == 'mp4'
        ? 'video/mp4'
        : extension == 'webm'
            ? 'video/webm'
            : extension == 'pdf'
                ? 'application/pdf'
                : null;
    if (contentType == null || (kind == 'pdf' && extension != 'pdf')
        || (kind == 'video' && !['mp4', 'webm'].contains(extension))) {
      setState(() => _authoringMessage = 'نوع الملف غير مدعوم.');
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted) return;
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
      if (!mounted) return;
      final response = await http.Response.fromStream(sent);
      if (!mounted) return;
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      if (response.statusCode != 201) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'فشل رفع الملف');
      }
      final refreshed = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (refreshed.statusCode != 200) throw Exception('تم رفع الملف لكن تعذر تحديث المستوى.');
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(jsonDecode(refreshed.body) as Map));
        _authoringMessage = kind == 'video' ? 'تم رفع الفيديو وربطه بالمحتوى' : 'تم رفع PDF وربطه بالمحتوى';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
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
      if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (request == null || !mounted) {
      id.dispose(); titleAr.dispose(); titleEn.dispose(); contentAr.dispose();
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (!mounted || token == null) {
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
      if (!mounted) return;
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
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 12),
                                          child: SelectableText(
                                            _localizedText(block['text']) ??
                                            block['code']?.toString() ??
                                            block['type']?.toString() ?? '',
                                          ),
                                        ),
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
                                        ],
                                      ),
                                    if (_canEditContent)
                                      OutlinedButton.icon(
                                        onPressed: () => _editLesson(level, Map<String, dynamic>.from(rawLesson)),
                                        icon: const Icon(Icons.edit_outlined),
                                        label: const Text('تحرير الدرس'),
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

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (!mounted) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted || token == null) return;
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
    if (!mounted) return;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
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
