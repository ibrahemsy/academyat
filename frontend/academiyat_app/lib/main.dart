import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:video_player/video_player.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http_parser/http_parser.dart';

import 'core/learning_helpers.dart';
import 'core/catalogue_models.dart';
import 'core/catalogue_filter.dart';
import 'features/catalogue/catalogue_service.dart';
import 'features/creator/creator_earnings_page.dart';
import 'features/creator/educator_profile_page.dart';
import 'features/creator/course_authoring_page.dart';
import 'features/creator/creator_payout_admin_page.dart';
import 'features/admin/commission_rules_page.dart';
import 'features/admin/course_pricing_page.dart';
import 'features/admin/marketplace_refund_admin_page.dart';
import 'features/admin/creator_workspace_review_page.dart';
import 'features/learning/my_courses_page.dart';
import 'features/learning/learner_course_page.dart';

const apiBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_API_URL',
  defaultValue: 'http://localhost:8080',
);

const certificatePageBaseUrl = String.fromEnvironment(
  'ACADEMIYAT_CERTIFICATE_PAGE_URL',
  defaultValue: '',
);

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
    _catalogueFuture = CatalogueService(apiBaseUrl: apiBaseUrl).load();
  }

  void _reloadCatalogue() {
    setState(() => _catalogueFuture = CatalogueService(apiBaseUrl: apiBaseUrl).load());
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
              tooltip: 'دوراتي التعليمية',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => MyCoursesPage(
                  apiBaseUrl: apiBaseUrl,
                  onOpenCourse: (academyId, courseId, enrollmentId) {
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => LearnerCoursePage(
                        apiBaseUrl: apiBaseUrl,
                        academyId: academyId,
                        courseId: courseId,
                        enrollmentId: enrollmentId,
                      ),
                    ));
                  },
                ),
              )),
              icon: const Icon(Icons.library_books_outlined),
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
                    apiBaseUrl: apiBaseUrl,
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
                  apiBaseUrl: apiBaseUrl,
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
  const _Navigation({
    required this.selectedIndex,
    required this.onSelected,
    required this.apiBaseUrl,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final String apiBaseUrl;

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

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
        const Divider(height: 24),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text('مساحة الطالب', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        ListTile(
          leading: const Icon(Icons.library_books_outlined),
          title: const Text('دوراتي التعليمية'),
          onTap: () => _open(
            context,
            MyCoursesPage(
              apiBaseUrl: apiBaseUrl,
              onOpenCourse: (academyId, courseId, enrollmentId) {
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => LearnerCoursePage(
                    apiBaseUrl: apiBaseUrl,
                    academyId: academyId,
                    courseId: courseId,
                    enrollmentId: enrollmentId,
                  ),
                ));
              },
            ),
          ),
        ),
        const Divider(height: 24),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text('مساحة المدرّس وصانع المحتوى', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: const Text('الملف المهني وإعداد مساحة العمل'),
          onTap: () => _open(context, EducatorProfilePage(apiBaseUrl: apiBaseUrl)),
        ),
        ListTile(
          leading: const Icon(Icons.account_balance_wallet_outlined),
          title: const Text('الأرباح وطلبات السحب'),
          onTap: () => _open(context, CreatorEarningsPage(apiBaseUrl: apiBaseUrl)),
        ),
        const Divider(height: 24),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text('إدارة المنصة', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        ListTile(
          leading: const Icon(Icons.fact_check_outlined),
          title: const Text('مراجعة طلبات صناع المحتوى'),
          onTap: () => _open(context, CreatorWorkspaceReviewPage(apiBaseUrl: apiBaseUrl)),
        ),
        ListTile(
          leading: const Icon(Icons.percent_outlined),
          title: const Text('قواعد العمولات'),
          onTap: () => _open(context, CommissionRulesPage(apiBaseUrl: apiBaseUrl)),
        ),
        ListTile(
          leading: const Icon(Icons.price_change_outlined),
          title: const Text('تسعير الدورات'),
          onTap: () => _open(context, CoursePricingPage(apiBaseUrl: apiBaseUrl)),
        ),
        ListTile(
          leading: const Icon(Icons.payments_outlined),
          title: const Text('طلبات سحب صناع المحتوى'),
          onTap: () => _open(context, CreatorPayoutAdminPage(apiBaseUrl: apiBaseUrl)),
        ),
        ListTile(
          leading: const Icon(Icons.assignment_return_outlined),
          title: const Text('مدفوعات السوق والاسترداد'),
          onTap: () => _open(context, MarketplaceRefundAdminPage(apiBaseUrl: apiBaseUrl)),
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
  late Future<List<Map<String, dynamic>>> _courseLevelProgress;
  late Future<List<Map<String, dynamic>>> _courseAssessmentProgress;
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
    _courseLevelProgress = Future.value(<Map<String, dynamic>>[]);
    _courseAssessmentProgress = Future.value(<Map<String, dynamic>>[]);
    _loadEnrollment();
    _checkAdminRole();
  }

  Future<List<Map<String, dynamic>>> _loadInstructorLearners() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final reportPath = _canEditCourse
        ? '/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/learners'
        : '/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/learners';
    final response = await http.get(
      Uri.parse('$apiBaseUrl$reportPath'),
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

  Future<List<Map<String, dynamic>>> _loadCourseLevelProgress() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final reportPath = _canEditCourse
        ? '/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/level-progress'
        : '/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/level-progress';
    final response = await http.get(
      Uri.parse('$apiBaseUrl$reportPath'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل تقدم المستويات (HTTP ${response.statusCode})');
    }
    return (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadCourseAssessmentProgress() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final reportPath = _canEditCourse
        ? '/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/assessment-progress'
        : '/api/v1/instructor/academies/${widget.academyId}/courses/${widget.courseId}/assessment-progress';
    final response = await http.get(
      Uri.parse('$apiBaseUrl$reportPath'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل نتائج الاختبارات (HTTP ${response.statusCode})');
    }
    return (decoded as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _copyLearnerReportCsv(List<Map<String, dynamic>> learners) async {
    String cell(Object? value) {
      final text = value?.toString() ?? '';
      return '"${text.replaceAll('"', '""')}"';
    }

    final rows = <List<Object?>>[
      ['البريد الإلكتروني', 'حالة التسجيل', 'تاريخ التسجيل', 'التقدم %',
        'الدروس المكتملة', 'الدروس المتتبعة', 'محاولات الاختبار',
        'متوسط الدرجات', 'آخر نشاط', 'الشهادة صادرة'],
      ...learners.map((learner) => <Object?>[
        learner['email'], learner['enrollmentStatus'], learner['enrolledAt'],
        learner['averageProgressPercent'], learner['completedLessons'],
        learner['trackedLessons'], learner['assessmentAttempts'],
        learner['averageAssessmentScore'], learner['lastActivityAt'],
        learner['hasIssuedCertificate'] == true ? 'نعم' : 'لا',
      ]),
    ];
    final csv = '﻿${rows.map((row) => row.map(cell).join(',')).join('\r\n')}';
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم نسخ التقرير بصيغة CSV؛ يمكنك لصقه مباشرة في Excel.')),
      );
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
              if (_canEditCourse) {
                _assignedInstructors = _loadAssignedInstructors();
                _instructorLearners = _loadInstructorLearners();
                _courseLevelProgress = _loadCourseLevelProgress();
                _courseAssessmentProgress = _loadCourseAssessmentProgress();
              } else if (_isAssignedInstructor) {
                _instructorLearners = _loadInstructorLearners();
                _courseLevelProgress = _loadCourseLevelProgress();
                _courseAssessmentProgress = _loadCourseAssessmentProgress();
              }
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
    final title = course['title'] is Map ? Map<String, dynamic>.from(course['title']) : <String, dynamic>{};
    final description = course['description'] is Map ? Map<String, dynamic>.from(course['description']) : <String, dynamic>{};
    final academic = course['academic'] is Map ? Map<String, dynamic>.from(course['academic']) : <String, dynamic>{};
    final delivery = course['delivery'] is Map ? Map<String, dynamic>.from(course['delivery']) : <String, dynamic>{};
    final arTitle = TextEditingController(text: title['ar']?.toString() ?? '');
    final enTitle = TextEditingController(text: title['en']?.toString() ?? '');
    final arDescription = TextEditingController(text: description['ar']?.toString() ?? '');
    final enDescription = TextEditingController(text: description['en']?.toString() ?? '');
    final subject = TextEditingController(text: academic['subjectId']?.toString() ?? '');
    final language = TextEditingController(text: course['language']?.toString() ?? 'ar');
    final supported = TextEditingController(
      text: (course['supportedLanguages'] as List? ?? const []).join(', '),
    );
    final deliveryMode = TextEditingController(text: delivery['mode']?.toString() ?? 'self_paced');
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('بيانات الدورة'),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(children: [
                TextField(controller: arTitle, decoration: const InputDecoration(labelText: 'اسم الدورة بالعربية')),
                TextField(controller: enTitle, decoration: const InputDecoration(labelText: 'اسم الدورة بالإنجليزية')),
                TextField(controller: arDescription, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'وصف الدورة بالعربية')),
                TextField(controller: enDescription, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'Course description (English)')),
                TextField(controller: subject, decoration: const InputDecoration(labelText: 'معرّف المادة / التخصص')),
                TextField(controller: language, decoration: const InputDecoration(labelText: 'لغة المحتوى الأساسية (ar / en ...)')),
                TextField(controller: supported, decoration: const InputDecoration(labelText: 'اللغات المدعومة، مفصولة بفواصل')),
                TextField(controller: deliveryMode, decoration: const InputDecoration(labelText: 'نمط التقديم (self_paced / instructor_led / blended)')),
                const SizedBox(height: 8),
                const Text('ستبقى المستويات والمدرسون وسياسة الوسائط كما هي. أي تعديل يعيد الدورة إلى المسودة ويطلب مراجعتها من جديد.'),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('حفظ البيانات')),
          ],
        ),
      ),
    );
    if (accepted != true) {
      arTitle.dispose(); enTitle.dispose(); arDescription.dispose(); enDescription.dispose();
      subject.dispose(); language.dispose(); supported.dispose(); deliveryMode.dispose();
      return;
    }
    try {
      if (arTitle.text.trim().isEmpty && enTitle.text.trim().isEmpty) {
        throw Exception('يجب إدخال اسم الدورة بالعربية أو الإنجليزية.');
      }
      final languages = supported.text.split(',').map((value) => value.trim().toLowerCase())
          .where((value) => value.isNotEmpty).toSet().toList();
      if (languages.isEmpty || language.text.trim().isEmpty) {
        throw Exception('حدد لغة المحتوى واللغات المدعومة.');
      }
      final document = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(course)) as Map,
      );
      document['title'] = {'ar': arTitle.text.trim(), 'en': enTitle.text.trim()};
      document['description'] = {'ar': arDescription.text.trim(), 'en': enDescription.text.trim()};
      document['language'] = language.text.trim().toLowerCase();
      document['supportedLanguages'] = languages;
      document['academic'] = {...academic, 'subjectId': subject.text.trim().isEmpty ? course['id'] : subject.text.trim()};
      document['delivery'] = {...delivery, 'mode': deliveryMode.text.trim()};
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'expectedVersion': course['contentVersion'], 'document': document}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] ?? 'تعذر حفظ بيانات الدورة' : 'تعذر حفظ بيانات الدورة');
      }
      if (mounted) setState(() {
        _course = Future.value(Map<String, dynamic>.from(body as Map));
        _courseEditorMessage = 'تم حفظ البيانات. أصبحت الدورة مسودة وتحتاج إلى مراجعة جديدة قبل النشر.';
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      arTitle.dispose(); enTitle.dispose(); arDescription.dispose(); enDescription.dispose();
      subject.dispose(); language.dispose(); supported.dispose(); deliveryMode.dispose();
    }
  }

  Future<void> _runCourseGovernanceAction(String path, String successMessage) async {
    if (!_canEditCourse) return;
    try {
      final token = await _tokenStorage.read(key: 'access_token');
      if (token == null) throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}$path'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(decoded is Map
            ? decoded['code']?.toString() ?? decoded['title']?.toString() ?? 'تعذر تنفيذ العملية'
            : 'تعذر تنفيذ العملية (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _course = _loadDocument('/api/v1/academies/${widget.academyId}/courses/${widget.courseId}');
        _courseEditorMessage = successMessage;
      });
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _loadEnrollment() async {
    final key = 'enrollment:${widget.academyId}:${widget.courseId}';
    final saved = await _tokenStorage.read(key: key);
    if (saved != null) {
      if (mounted) setState(() => _enrollmentId = saved);
      return;
    }
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) return;
      for (final item in decoded.whereType<Map>()) {
        if (item['academyId']?.toString() == widget.academyId
            && item['courseId']?.toString() == widget.courseId
            && (item['status'] == 'active' || item['status'] == 'completed')) {
          final id = item['enrollmentId'].toString();
          await _tokenStorage.write(key: key, value: id);
          if (mounted) setState(() => _enrollmentId = id);
          return;
        }
      }
    } catch (_) {
      // Enrollment discovery is retried when the learner revisits the course.
    }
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
      if (response.statusCode == 402 && body is Map && body['code'] == 'payment_required') {
        await _startPaidCheckout(token);
        return;
      }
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


  Future<void> _startPaidCheckout(String token) async {
    final pendingOrderKey = 'pending-order:${widget.academyId}:${widget.courseId}';
    Map<String, dynamic>? orderBody;
    final savedOrderId = await _tokenStorage.read(key: pendingOrderKey);
    if (savedOrderId != null) {
      final savedResponse = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/learning/checkout/orders/$savedOrderId'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (savedResponse.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(savedResponse.bodyBytes));
        if (decoded is Map) {
          final saved = Map<String, dynamic>.from(decoded);
          if (saved['status'] == 'paid') {
            await _loadEnrollment();
            await _tokenStorage.delete(key: pendingOrderKey);
            if (mounted) setState(() => _enrollmentMessage = 'تم اعتماد الدفع وتفعيل التسجيل.');
            return;
          }
          if (saved['status'] == 'payment_review') {
            if (mounted) setState(() => _enrollmentMessage = 'إثبات الدفع لهذا الطلب قيد مراجعة الإدارة.');
            return;
          }
          if (saved['status'] == 'pending_payment') orderBody = saved;
        }
      }
      if (orderBody == null) await _tokenStorage.delete(key: pendingOrderKey);
    }

    String? currencyFallback;
    if (orderBody == null) {
      final idempotencyStorageKey =
          'pending-order-idempotency:${widget.academyId}:${widget.courseId}';
      final intentStorageKey =
          'pending-order-intent:${widget.academyId}:${widget.courseId}';
      Map<String, String>? checkoutDetails;
      String? idempotencyKey;

      // Keep the exact currency/country paired with the idempotency key.
      // A retry after a lost response must replay the same checkout intent.
      final savedIntent = await _tokenStorage.read(key: intentStorageKey);
      if (savedIntent != null) {
        try {
          final decodedIntent = jsonDecode(savedIntent);
          if (decodedIntent is Map) {
            final saved = Map<String, dynamic>.from(decodedIntent);
            final currency = saved['currencyCode']?.toString() ?? '';
            final country = saved['countryCode']?.toString() ?? '';
            final key = saved['idempotencyKey']?.toString() ?? '';
            if (currency.length == 3 &&
                (country.isEmpty || country.length == 2) &&
                key.isNotEmpty) {
              checkoutDetails = {
                'currencyCode': currency,
                'countryCode': country,
              };
              idempotencyKey = key;
            }
          }
        } catch (_) {
          // Invalid local intent is discarded and the learner is asked again.
        }
      }

      if (checkoutDetails == null) {
        final currencyController = TextEditingController();
        final countryController = TextEditingController();
        checkoutDetails = await showDialog<Map<String, String>>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('شراء الدورة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('أدخل العملة ورمز الدولة لعرض السعر المعتمد لهذه الدورة.'),
                const SizedBox(height: 12),
                TextField(
                  controller: currencyController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 3,
                  decoration: const InputDecoration(labelText: 'رمز العملة (مثال GBP أو USD)', border: OutlineInputBorder()),
                ),
                TextField(
                  controller: countryController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 2,
                  decoration: const InputDecoration(labelText: 'رمز الدولة (اختياري، مثال GB)', border: OutlineInputBorder()),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final currency = currencyController.text.trim().toUpperCase();
                  final country = countryController.text.trim().toUpperCase();
                  if (currency.length != 3 || (country.isNotEmpty && country.length != 2)) return;
                  Navigator.pop(dialogContext, {'currencyCode': currency, 'countryCode': country});
                },
                child: const Text('متابعة'),
              ),
            ],
          ),
        );
        currencyController.dispose();
        countryController.dispose();
        if (checkoutDetails == null) return;
      }

      idempotencyKey ??= await _tokenStorage.read(key: idempotencyStorageKey);
      if (idempotencyKey == null || idempotencyKey.isEmpty) {
        idempotencyKey = 'checkout-${DateTime.now().microsecondsSinceEpoch}';
      }
      // Persist the complete request intent before the network call so retries
      // cannot accidentally reuse a key with a different currency or country.
      await _tokenStorage.write(key: idempotencyStorageKey, value: idempotencyKey);
      await _tokenStorage.write(
        key: intentStorageKey,
        value: jsonEncode({
          'currencyCode': checkoutDetails['currencyCode'],
          'countryCode': checkoutDetails['countryCode'],
          'idempotencyKey': idempotencyKey,
        }),
      );

      final orderResponse = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/learning/checkout/orders'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'academyId': widget.academyId,
          'courseId': widget.courseId,
          'currencyCode': checkoutDetails['currencyCode'],
          'countryCode': checkoutDetails['countryCode']!.isEmpty ? null : checkoutDetails['countryCode'],
          'idempotencyKey': idempotencyKey,
        }),
      ).timeout(const Duration(seconds: 20));
      final decodedOrder = jsonDecode(utf8.decode(orderResponse.bodyBytes));
      if (orderResponse.statusCode != 200 || decodedOrder is! Map) {
        throw Exception(decodedOrder is Map
            ? decodedOrder['code'] ?? decodedOrder['title'] ?? 'تعذر إنشاء طلب الشراء'
            : 'تعذر إنشاء طلب الشراء');
      }
      orderBody = Map<String, dynamic>.from(decodedOrder);
      currencyFallback = checkoutDetails['currencyCode'];
      await _tokenStorage.write(key: pendingOrderKey, value: orderBody['id'].toString());
      await _tokenStorage.delete(key: intentStorageKey);
      await _tokenStorage.delete(key: idempotencyStorageKey);
    }

    if (!mounted) return;
    final orderId = orderBody['id'].toString();
    final totalMinor = orderBody['totalAmountMinor'] ?? orderBody['total_amount_minor'];
    final currency = orderBody['currencyCode'] ?? orderBody['currency_code'] ?? currencyFallback ?? '';
    final providerController = TextEditingController(text: 'sham_cash');
    final payerController = TextEditingController();
    final evidenceController = TextEditingController();
    final noteController = TextEditingController();
    final proof = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إرسال إثبات الدفع'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('قيمة الطلب: ${formatMinorCurrency((totalMinor as num?) ?? 0, currency.toString())}'),
              const SizedBox(height: 12),
              TextField(
                controller: providerController,
                decoration: const InputDecoration(
                  labelText: 'طريقة الدفع',
                  helperText: 'sham_cash أو in_person أو bank_transfer أو other_local',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: payerController,
                decoration: const InputDecoration(
                  labelText: 'رقم الحوالة أو مرجع الدفع',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: evidenceController,
                readOnly: true,
                decoration: const InputDecoration(
                  labelText: 'مرجع ملف الإثبات',
                  helperText: 'ارفع صورة أو PDF، وسيُملأ المرجع تلقائياً',
                  border: OutlineInputBorder(),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
                    withReadStream: true,
                    withData: false,
                  );
                  if (picked == null || picked.files.isEmpty) return;
                  final file = picked.files.single;
                  final extension = (file.extension ?? file.name.split('.').last).toLowerCase();
                  final contentType = extension == 'pdf'
                      ? 'application/pdf'
                      : extension == 'png'
                          ? 'image/png'
                          : extension == 'jpg' || extension == 'jpeg'
                              ? 'image/jpeg'
                              : null;
                  final stream = file.readStream ??
                      (file.bytes == null ? null : Stream<List<int>>.value(file.bytes!));
                  if (contentType == null || stream == null) return;
                  final token = await _tokenStorage.read(key: 'access_token');
                  if (token == null) return;
                  try {
                    final upload = http.MultipartRequest(
                      'POST',
                      Uri.parse('$apiBaseUrl/api/v1/learning/checkout/orders/$orderId/evidence'),
                    );
                    upload.headers['Authorization'] = 'Bearer $token';
                    upload.files.add(http.MultipartFile(
                      'file', stream, file.size, filename: file.name,
                      contentType: MediaType.parse(contentType),
                    ));
                    final sent = await upload.send().timeout(const Duration(minutes: 2));
                    final response = await http.Response.fromStream(sent);
                    final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
                    if (response.statusCode != 201 || body is! Map) {
                      throw Exception(body is Map ? body['code'] ?? 'تعذر رفع الإثبات' : 'تعذر رفع الإثبات');
                    }
                    evidenceController.text = body['evidenceReference'].toString();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم رفع الإثبات بشكل خاص وآمن.')),
                      );
                    }
                  } catch (error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('رفع صورة أو PDF لإثبات الدفع'),
              ),
              TextField(
                controller: noteController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'ملاحظة للإدارة',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('لاحقاً'),
          ),
          FilledButton(
            onPressed: () {
              final provider = providerController.text.trim().toLowerCase();
              const providers = {'sham_cash', 'in_person', 'bank_transfer', 'other_local'};
              if (!providers.contains(provider)
                  || (payerController.text.trim().isEmpty && evidenceController.text.trim().isEmpty)) return;
              Navigator.pop(dialogContext, {
                'providerKey': provider,
                'payerReference': payerController.text.trim(),
                'evidenceReference': evidenceController.text.trim(),
                'learnerNote': noteController.text.trim(),
              });
            },
            child: const Text('إرسال للمراجعة'),
          ),
        ],
      ),
    );
    providerController.dispose();
    payerController.dispose();
    evidenceController.dispose();
    noteController.dispose();
    if (proof == null) {
      if (mounted) setState(() => _enrollmentMessage = 'تم حفظ طلب الشراء. أعد الضغط على زر الالتحاق لإرسال إثبات الدفع.');
      return;
    }

    final proofResponse = await http.post(
      Uri.parse('$apiBaseUrl/api/v1/learning/checkout/orders/$orderId/manual-payment'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(proof),
    ).timeout(const Duration(seconds: 20));
    final proofBody = jsonDecode(utf8.decode(proofResponse.bodyBytes));
    if (proofResponse.statusCode != 201) {
      throw Exception(proofBody is Map
          ? proofBody['code'] ?? proofBody['title'] ?? 'تعذر إرسال إثبات الدفع'
          : 'تعذر إرسال إثبات الدفع');
    }
    if (mounted) {
      setState(() => _enrollmentMessage = 'تم إرسال إثبات الدفع بنجاح. سيُفعّل التسجيل بعد موافقة إدارة الأكاديمية.');
    }
  }

  Future<void> _manageCoursePrice() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    final currency = TextEditingController();
    final amount = TextEditingController();
    final country = TextEditingController();
    final reason = TextEditingController();
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تحديد سعر الدورة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: currency, textCapitalization: TextCapitalization.characters,
                maxLength: 3, decoration: const InputDecoration(labelText: 'العملة (GBP / USD)', border: OutlineInputBorder())),
              TextField(controller: amount, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'السعر بوحدات العملة الصغرى', helperText: 'مثال: 1250 = 12.50 عند عملة ذات منزلتين عشريتين', border: OutlineInputBorder())),
              TextField(controller: country, textCapitalization: TextCapitalization.characters,
                maxLength: 2, decoration: const InputDecoration(labelText: 'الدولة (اختياري، GB)', border: OutlineInputBorder())),
              TextField(controller: reason, maxLines: 2,
                decoration: const InputDecoration(labelText: 'سبب تعديل السعر', border: OutlineInputBorder())),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final code = currency.text.trim().toUpperCase();
              final countryCode = country.text.trim().toUpperCase();
              final minor = int.tryParse(amount.text.trim());
              if (code.length != 3 || minor == null || minor <= 0
                  || (countryCode.isNotEmpty && countryCode.length != 2)
                  || reason.text.trim().length < 3) return;
              Navigator.pop(dialogContext, {
                'currencyCode': code,
                'amountMinor': minor.toString(),
                'countryCode': countryCode,
                'reason': reason.text.trim(),
              });
            },
            child: const Text('حفظ السعر'),
          ),
        ],
      ),
    );
    currency.dispose();
    amount.dispose();
    country.dispose();
    reason.dispose();
    if (values == null) return;
    try {
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/price'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'currencyCode': values['currencyCode'],
          'amountMinor': int.parse(values['amountMinor']!),
          'countryCode': values['countryCode']!.isEmpty ? null : values['countryCode'],
          'reason': values['reason'],
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] ?? 'تعذر حفظ السعر' : 'تعذر حفظ السعر');
      }
      if (mounted) setState(() => _courseEditorMessage = 'تم حفظ السعر وتسجيل التعديل في سجل التدقيق.');
    } catch (error) {
      if (mounted) setState(() => _courseEditorMessage = error.toString().replaceFirst('Exception: ', ''));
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
      allowedExtensions: kind == 'video' ? ['mp4', 'webm'] : ['pdf'],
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
    if (picked == null || picked.files.isEmpty) return;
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
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (_canEditCourse) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('مراجعة واعتماد الدورة', style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 6),
                            const Text('اعتمد كل مستوى بعد اكتمال مراجعته، ثم انشر الدورة عندما تصبح جميع المستويات معتمدة.'),
                            if (_courseEditorMessage != null) Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(_courseEditorMessage!),
                            ),
                            for (final level in levels)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(_localizedText(level['title']) ?? level['id']?.toString() ?? 'مستوى'),
                                subtitle: Text('الحالة: ${level['status'] ?? 'draft'} • المراجعة: ${level['reviewStatus'] ?? 'needs_review'}'),
                                trailing: OutlinedButton(
                                  onPressed: level['reviewStatus'] == 'approved' ? null : () => _runCourseGovernanceAction(
                                    '/levels/${Uri.encodeComponent(level['id'].toString())}/approve',
                                    'تم اعتماد المستوى. يمكنك متابعة مراجعة بقية المستويات.',
                                  ),
                                  child: const Text('اعتماد المستوى'),
                                ),
                              ),
                            FilledButton.icon(
                              onPressed: levels.isEmpty || levels.any((level) => level['reviewStatus'] != 'approved')
                                  ? null
                                  : () => _runCourseGovernanceAction(
                                      '/publish',
                                      'تم نشر الدورة بنجاح.',
                                    ),
                              icon: const Icon(Icons.publish_outlined),
                              label: const Text('نشر الدورة بعد اكتمال الاعتمادات'),
                            ),
                            if (levels.isEmpty || levels.any((level) => level['reviewStatus'] != 'approved'))
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Text('لن يتاح النشر حتى اعتماد جميع المستويات.'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  Text(_localizedText(course['title']) ?? widget.courseId,
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text(_localizedText(course['description']) ?? ''),
                  if (_isAssignedInstructor || _canEditCourse) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                              _canEditCourse ? 'تقرير الطلاب وأداء الدورة' : 'طلاب الدورة ومتابعة تقدمهم',
                              style: Theme.of(context).textTheme.titleLarge),
                        ),
                        IconButton(
                          tooltip: 'تحديث تقدم الطلاب',
                          onPressed: () => setState(() {
                            _instructorLearners = _loadInstructorLearners();
                            _courseLevelProgress = _loadCourseLevelProgress();
                            _courseAssessmentProgress = _loadCourseAssessmentProgress();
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
                        final averageProgress = learners.isEmpty ? 0.0 :
                            learners.fold<double>(0, (sum, item) =>
                                sum + ((item['averageProgressPercent'] as num?)?.toDouble() ?? 0)) /
                                learners.length;
                        final totalAttempts = learners.fold<int>(0, (sum, item) =>
                            sum + ((item['assessmentAttempts'] as num?)?.toInt() ?? 0));
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: OutlinedButton.icon(
                                onPressed: () => _copyLearnerReportCsv(learners),
                                icon: const Icon(Icons.table_view_outlined),
                                label: const Text('نسخ تقرير الطلاب إلى Excel (CSV)'),
                              ),
                            ),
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
                                Chip(label: Text('متوسط التقدم: ${averageProgress.toStringAsFixed(1)}%')),
                                Chip(label: Text('محاولات الاختبارات: $totalAttempts')),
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
                  if (_isAssignedInstructor || _canEditCourse) ...[
                    const SizedBox(height: 12),
                    Text('تفصيل التقدم حسب المستوى',
                        style: Theme.of(context).textTheme.titleMedium),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _courseLevelProgress,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return Text('تعذر تحميل تقرير المستويات: ${snapshot.error}');
                        }
                        final levels = snapshot.data ?? const <Map<String, dynamic>>[];
                        if (levels.isEmpty) {
                          return const Text('لا توجد بيانات تقدم مسجلة للمستويات حتى الآن.');
                        }
                        return Column(
                          children: [
                            for (final level in levels)
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.layers_outlined),
                                  title: Text(level['levelId']?.toString() ?? 'مستوى'),
                                  subtitle: Text(
                                    'الدروس المكتملة: ${level['completedLessons'] ?? 0} من ${level['trackedLessons'] ?? 0}'
                                    ' • الطلاب النشطون: ${level['studentsWithProgress'] ?? 0}'
                                    ' • آخر نشاط: ${level['lastActivityAt'] ?? '—'}',
                                  ),
                                  trailing: Text('${level['averageProgressPercent'] ?? 0}%'),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (_isAssignedInstructor || _canEditCourse) ...[
                    const SizedBox(height: 12),
                    Text('تحليل نتائج الاختبارات',
                        style: Theme.of(context).textTheme.titleMedium),
                    FutureBuilder<List<Map<String, dynamic>>>(
                      future: _courseAssessmentProgress,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return Text('تعذر تحميل تحليل الاختبارات: ${snapshot.error}');
                        }
                        final assessments = snapshot.data ?? const <Map<String, dynamic>>[];
                        if (assessments.isEmpty) {
                          return const Text('لا توجد محاولات اختبارات مسلّمة حتى الآن.');
                        }
                        return Column(
                          children: [
                            for (final assessment in assessments)
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.quiz_outlined),
                                  title: Text(assessment['assessmentId']?.toString() ?? 'اختبار'),
                                  subtitle: Text(
                                    'المحاولات: ${assessment['attempts'] ?? 0}'
                                    ' • الطلاب: ${assessment['studentsWithAttempts'] ?? 0}'
                                    ' • ناجحة: ${assessment['passedAttempts'] ?? 0} من ${assessment['gradedAttempts'] ?? 0}'
                                    ' • آخر تسليم: ${assessment['lastSubmissionAt'] ?? '—'}',
                                  ),
                                  trailing: Text(assessment['averageScorePercent'] == null
                                      ? '—'
                                      : '${assessment['averageScorePercent']}%'),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                  if (_canEditCourse || _isAssignedInstructor) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => CourseAuthoringPage(
                            apiBaseUrl: apiBaseUrl,
                            academyId: widget.academyId,
                            courseId: widget.courseId,
                            course: course,
                          ),
                        ));
                        if (mounted) {
                          final token = await _tokenStorage.read(key: 'access_token');
                          if (token != null) {
                            final refreshed = await http.get(
                              Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}'),
                              headers: {'Authorization': 'Bearer $token'},
                            ).timeout(const Duration(seconds: 15));
                            if (refreshed.statusCode == 200 && mounted) {
                              setState(() => _course = Future.value(
                                Map<String, dynamic>.from(jsonDecode(utf8.decode(refreshed.bodyBytes)) as Map),
                              ));
                            }
                          }
                        }
                      },
                      icon: const Icon(Icons.edit_note_outlined),
                      label: const Text('استوديو إعداد الدروس والاختبارات'),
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
                  if (_canEditCourse) ...[
                    FilledButton.tonalIcon(
                      onPressed: _manageCoursePrice,
                      icon: const Icon(Icons.sell_outlined),
                      label: const Text('إدارة سعر الدورة'),
                    ),
                    if (_courseEditorMessage != null) Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_courseEditorMessage!),
                    ),
                    const SizedBox(height: 12),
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
    if (picked == null || picked.files.isEmpty) return;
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

  Future<void> _linkAssessmentsToLesson(
    Map<String, dynamic> level,
    Map<String, dynamic> lesson,
  ) async {
    final assessments = (level['assessments'] as List? ?? const [])
        .whereType<Map>()
        .where((item) => item['id'] != null)
        .toList();
    if (assessments.isEmpty) {
      if (mounted) setState(() => _authoringMessage = 'أضف اختباراً إلى المستوى أولاً.');
      return;
    }

    final selected = (lesson['assessmentRefs'] as List? ?? const [])
        .map((item) => item.toString())
        .toSet();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('ربط الاختبارات بالدرس'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final assessment in assessments)
                      CheckboxListTile(
                        value: selected.contains(assessment['id'].toString()),
                        title: Text(
                          _localizedText(assessment['title']) ??
                              assessment['id'].toString(),
                        ),
                        subtitle: Text(
                          '${(assessment['questions'] as List? ?? const []).length} سؤال • ${assessment['status'] ?? 'draft'}',
                        ),
                        onChanged: (checked) => refreshDialog(() {
                          final id = assessment['id'].toString();
                          if (checked == true) {
                            selected.add(id);
                          } else {
                            selected.remove(id);
                          }
                        }),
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
                child: const Text('حفظ الربط'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true) return;

    final updated = Map<String, dynamic>.from(lesson);
    updated['assessmentRefs'] = selected.toList()..sort();
    await _saveLessonDocument(level, updated);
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
    String selectedUnitId = units.first['id'].toString();
    List<Map> lessonsForSelectedUnit() {
      final selected = units.firstWhere((item) => item['id'].toString() == selectedUnitId);
      return (selected['lessons'] as List? ?? const []).whereType<Map>().toList();
    }
    final id = TextEditingController();
    final titleAr = TextEditingController();
    final titleEn = TextEditingController();
    final contentAr = TextEditingController();
    String placement = 'end';
    String? anchor = lessonsForSelectedUnit().isEmpty
        ? null : lessonsForSelectedUnit().first['id'].toString();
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
                    DropdownButtonFormField<String>(
                      value: selectedUnitId,
                      decoration: const InputDecoration(labelText: 'الوحدة التي سيضاف إليها الدرس'),
                      items: units.map((item) => DropdownMenuItem(
                        value: item['id'].toString(),
                        child: Text(_localizedText(item['title']) ?? item['id'].toString()),
                      )).toList(),
                      onChanged: (value) => refreshDialog(() {
                        selectedUnitId = value ?? selectedUnitId;
                        final lessons = lessonsForSelectedUnit();
                        anchor = lessons.isEmpty ? null : lessons.first['id'].toString();
                        placement = 'end';
                      }),
                    ),
                    TextField(controller: id, decoration: const InputDecoration(labelText: 'معرّف الدرس')),
                    TextField(controller: titleAr, decoration: const InputDecoration(labelText: 'عنوان الدرس بالعربية')),
                    TextField(controller: titleEn, decoration: const InputDecoration(labelText: 'عنوان الدرس بالإنجليزية')),
                    TextField(controller: contentAr, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'محتوى الدرس')),
                    DropdownButtonFormField<String>(
                      value: placement,
                      decoration: const InputDecoration(labelText: 'موضع الدرس'),
                      items: lessonsForSelectedUnit().isEmpty
                          ? const [DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة'))]
                          : const [
                              DropdownMenuItem(value: 'before', child: Text('قبل درس')),
                              DropdownMenuItem(value: 'after', child: Text('بعد درس')),
                              DropdownMenuItem(value: 'end', child: Text('نهاية الوحدة')),
                            ],
                      onChanged: (value) => refreshDialog(() => placement = value ?? 'end'),
                    ),
                    if (placement != 'end' && lessonsForSelectedUnit().isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: anchor,
                        decoration: const InputDecoration(labelText: 'الدرس المرجعي'),
                        items: lessonsForSelectedUnit().map((item) => DropdownMenuItem(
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
                  'unitId': selectedUnitId,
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
          'unitId': request['unitId'],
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


  Future<void> _addAssessment(Map<String, dynamic> level) async {
    final idController = TextEditingController();
    final titleController = TextEditingController();
    final maxAttemptsController = TextEditingController(text: '3');
    final request = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء اختبار جديد'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idController,
                  decoration: const InputDecoration(
                    labelText: 'معرّف الاختبار',
                    hintText: 'quiz_level1_01',
                    helperText: 'استخدم الحروف الإنجليزية والأرقام والشرطة فقط.',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'عنوان الاختبار'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: maxAttemptsController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'الحد الأقصى للمحاولات',
                    helperText: 'من 1 إلى 100',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'id': idController.text.trim(),
                'title': titleController.text.trim(),
                'maxAttempts': maxAttemptsController.text.trim(),
              }),
              child: const Text('إنشاء'),
            ),
          ],
        ),
      ),
    );
    idController.dispose();
    titleController.dispose();
    maxAttemptsController.dispose();
    if (request == null) return;

    final assessmentId = request['id'] ?? '';
    final title = request['title'] ?? '';
    final maxAttempts = int.tryParse(request['maxAttempts'] ?? '');
    if (maxAttempts == null || maxAttempts < 1 || maxAttempts > 100) {
      if (mounted) setState(() => _authoringMessage = 'حدد عدداً صحيحاً للمحاولات بين 1 و100.');
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}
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
                                    if (_canEditContent && assessments.isNotEmpty)
                                      OutlinedButton.icon(
                                        onPressed: () => _linkAssessmentsToLesson(
                                          level,
                                          Map<String, dynamic>.from(rawLesson),
                                        ),
                                        icon: const Icon(Icons.link_outlined),
                                        label: const Text('ربط الاختبارات بالدرس'),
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
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _addAssessment(level),
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة اختبار إلى المستوى'),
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
                if (snapshot.hasError) return const Center(child: Text('تعذر تشغيل الفيديو. تحقق من الاتصال أو صلاحية الوصول ثم أعد المحاولة.'));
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
                      ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: _controller,
                        builder: (context, value, child) {
                          final position = value.position;
                          final duration = value.duration;
                          final elapsed = '${position.inMinutes.toString().padLeft(2, '0')}:${(position.inSeconds % 60).toString().padLeft(2, '0')}';
                          final total = '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              children: [
                                IconButton(
                                  tooltip: 'تقديم 10 ثوانٍ',
                                  onPressed: duration > Duration.zero
                                      ? () => _controller.seekTo(
                                            position + const Duration(seconds: 10) > duration
                                                ? duration
                                                : position + const Duration(seconds: 10),
                                          )
                                      : null,
                                  icon: const Icon(Icons.forward_10),
                                ),
                                IconButton.filledTonal(
                                  tooltip: value.isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                                  iconSize: 32,
                                  onPressed: value.isPlaying ? _controller.pause : _controller.play,
                                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                                ),
                                IconButton(
                                  tooltip: 'ترجيع 10 ثوانٍ',
                                  onPressed: position > Duration.zero
                                      ? () => _controller.seekTo(
                                            position - const Duration(seconds: 10) < Duration.zero
                                                ? Duration.zero
                                                : position - const Duration(seconds: 10),
                                          )
                                      : null,
                                  icon: const Icon(Icons.replay_10),
                                ),
                                Text('$elapsed / $total', textDirection: TextDirection.ltr),
                                PopupMenuButton<double>(
                                  tooltip: 'سرعة التشغيل',
                                  initialValue: value.playbackSpeed,
                                  onSelected: _controller.setPlaybackSpeed,
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(value: 0.75, child: Text('0.75×')),
                                    PopupMenuItem(value: 1.0, child: Text('1.0×')),
                                    PopupMenuItem(value: 1.25, child: Text('1.25×')),
                                    PopupMenuItem(value: 1.5, child: Text('1.5×')),
                                    PopupMenuItem(value: 2.0, child: Text('2.0×')),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text('${value.playbackSpeed.toStringAsFixed(2)}×'),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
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
  bool _historyLoading = false;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _history = [];
  String? _historyError;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (_historyLoading) return;
    final token = await _tokenStorage.read(key: 'access_token');
    final enrollmentId = await _tokenStorage.read(
      key: 'enrollment:${widget.academyId}:${widget.courseId}',
    );
    if (token == null || enrollmentId == null) return;
    if (mounted) setState(() { _historyLoading = true; _historyError = null; });
    try {
      final assessmentId = widget.assessment['id'].toString();
      final response = await http.get(
        Uri.parse(widget.levelId == null
            ? '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/assessments/$assessmentId/attempts'
            : '$apiBaseUrl/api/v1/learning/enrollments/$enrollmentId/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments/$assessmentId/attempts'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] : 'تعذر تحميل سجل المحاولات');
      }
      final rows = (body is Map ? body['attempts'] as List? : null) ?? const [];
      if (mounted) setState(() {
        _history = rows.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
      });
    } catch (error) {
      if (mounted) setState(() => _historyError = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting || _result != null) return;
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
      await _loadHistory();
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      if (mounted) setState(() => _error = message.contains('max_attempts_reached')
          ? 'لقد استنفدت عدد المحاولات المسموح بها لهذا الاختبار.'
          : message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxAttempts = widget.assessment['maxAttempts'] is num
        ? (widget.assessment['maxAttempts'] as num).toInt()
        : null;
    final attemptsExhausted = maxAttempts != null && _history.length >= maxAttempts;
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
            if (widget.assessment['maxAttempts'] is num)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.hourglass_bottom),
                  title: const Text('المحاولات المتبقية'),
                  subtitle: Text(
                    (((widget.assessment['maxAttempts'] as num).toInt() - _history.length).clamp(0, 100)).toString()
                    + ' من ' + widget.assessment['maxAttempts'].toString(),
                  ),
                ),
              ),
            if (_historyLoading) const LinearProgressIndicator(),
            if (_historyError != null)
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('تعذر تحميل سجل المحاولات'),
                subtitle: Text(_historyError!),
                trailing: IconButton(onPressed: _loadHistory, icon: const Icon(Icons.refresh)),
              ),
            if (_history.isNotEmpty)
              Card(
                child: ExpansionTile(
                  leading: const Icon(Icons.history),
                  title: Text('سجل محاولاتك (' + _history.length.toString() + ')'),
                  children: [
                    for (final attempt in _history)
                      ListTile(
                        leading: Icon(attempt['passed'] == true ? Icons.verified_outlined : Icons.assignment_outlined),
                        title: Text(attempt['passed'] == true ? 'اجتياز الاختبار' : 'لم يتم اجتياز الاختبار'),
                        subtitle: Text(
                          (attempt['score'] ?? '—').toString() + ' / ' + (attempt['maxScore'] ?? '—').toString() + ' • الإصدار ' + (attempt['assessmentVersion'] ?? '—').toString(),
                        ),
                        trailing: attempt['submittedAt'] == null
                            ? null
                            : Text(DateTime.tryParse(attempt['submittedAt'].toString())?.toLocal().toString().substring(0, 16) ?? ''),
                      ),
                  ],
                ),
              ),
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
            if (attemptsExhausted)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('لقد استنفدت عدد المحاولات المسموح بها لهذا الاختبار.'),
              ),
            FilledButton(
              onPressed: _submitting || _result != null || attemptsExhausted ? null : _submit,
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
          appBar: AppBar(
            title: const Text('الحساب الشخصي'),
            actions: [
              IconButton(
                tooltip: 'تحديث بيانات الحساب والعضويات',
                onPressed: _busy ? null : _loadProfile,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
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
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _profile!['emailConfirmed'] == true
                                    ? Icons.verified_outlined
                                    : Icons.info_outline,
                                size: 18,
                                color: _profile!['emailConfirmed'] == true
                                    ? Colors.green
                                    : Theme.of(context).colorScheme.secondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _profile!['emailConfirmed'] == true
                                    ? 'البريد الإلكتروني مؤكد'
                                    : 'البريد الإلكتروني غير مؤكد',
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              'عضويات الأكاديميات',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if ((_profile!['memberships'] as List? ?? const []).isEmpty)
                            const Card(
                              child: ListTile(
                                leading: Icon(Icons.school_outlined),
                                title: Text('لا توجد عضويات مرتبطة بهذا الحساب'),
                                subtitle: Text('يمكنك الانضمام إلى أكاديمية عند توفر التسجيل.'),
                              ),
                            )
                          else
                            for (final membership in (_profile!['memberships'] as List).whereType<Map>())
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.school_outlined),
                                  title: Text(
                                    membership['academyName']?.toString()
                                        ?? membership['academyId']?.toString()
                                        ?? 'أكاديمية',
                                  ),
                                  subtitle: Text(
                                    'الدور: ${membership['role'] ?? 'member'} • الحالة: ${membership['status'] ?? 'unknown'}',
                                  ),
                                  trailing: Icon(
                                    membership['status'] == 'active'
                                        ? Icons.check_circle_outline
                                        : Icons.schedule_outlined,
                                    color: membership['status'] == 'active'
                                        ? Colors.green
                                        : Theme.of(context).colorScheme.secondary,
                                  ),
                                ),
                              ),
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
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => const EducatorProfilePage(apiBaseUrl: apiBaseUrl),
                            )),
                            icon: const Icon(Icons.co_present_outlined),
                            label: const Text('ملف المدرّس والمبدع'),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.tonalIcon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => const CreatorEarningsPage(apiBaseUrl: apiBaseUrl),
                            )),
                            icon: const Icon(Icons.account_balance_wallet_outlined),
                            label: const Text('أرباح المبدع وطلب السحب'),
                          ),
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

class ManualPaymentReviewPage extends StatefulWidget {
  const ManualPaymentReviewPage({required this.academyId, super.key});
  final String academyId;

  @override
  State<ManualPaymentReviewPage> createState() => _ManualPaymentReviewPageState();
}

class _ManualPaymentReviewPageState extends State<ManualPaymentReviewPage> {
  late Future<List<Map<String, dynamic>>> _pending;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _pending = _loadPending();
  }

  Future<List<Map<String, dynamic>>> _loadPending() async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('سجّل الدخول مجدداً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/manual-payments/pending'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل طلبات الدفع (HTTP ${response.statusCode})');
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _downloadEvidence(Map<String, dynamic> item) async {
    final reference = (item['evidenceReference'] ?? '').toString();
    const prefix = 'payment-evidence:';
    if (!reference.startsWith(prefix)) return;
    final evidenceId = reference.substring(prefix.length);
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() => _busy = true);
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/manual-payments/evidence/$evidenceId'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw Exception('تعذر تنزيل الإثبات (HTTP ${response.statusCode})');
      }
      final disposition = response.headers['content-disposition'] ?? '';
      final filename = RegExp(r'filename="?([^";]+)"?')
              .firstMatch(disposition)
              ?.group(1) ??
          'payment-evidence-$evidenceId.pdf';
      final saved = await FilePicker.platform.saveFile(
        fileName: filename,
        bytes: response.bodyBytes,
      );
      if (mounted) setState(() => _message = saved == null
          ? 'تم تحميل الإثبات، لكن لم يتم اختيار مكان حفظه.'
          : 'تم تنزيل ملف الإثبات.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(Map<String, dynamic> item, bool approve) async {
    final noteController = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'اعتماد الدفع' : 'رفض إثبات الدفع'),
        content: TextField(
          controller: noteController,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: approve ? 'ملاحظة (اختيارية)' : 'سبب الرفض (مطلوب)',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () {
              final value = noteController.text.trim();
              if (!approve && value.length < 3) return;
              Navigator.pop(dialogContext, value);
            },
            child: Text(approve ? 'اعتماد' : 'رفض'),
          ),
        ],
      ),
    );
    noteController.dispose();
    if (note == null) return;
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/manual-payments/${item['id']}/review'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'approve': approve, 'reviewNote': note}),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['code'] ?? body['title'] ?? 'تعذر حفظ قرار المراجعة' : 'تعذر حفظ قرار المراجعة');
      }
      if (mounted) {
        setState(() {
          _message = approve
              ? 'تم اعتماد الدفع وتفعيل تسجيل الطالب.'
              : 'تم رفض الإثبات وإعادة الطلب إلى حالة انتظار الدفع.';
          _pending = _loadPending();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('مراجعة إثباتات الدفع'),
            actions: [
              IconButton(
                tooltip: 'تحديث',
                onPressed: _busy ? null : () => setState(() => _pending = _loadPending()),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: FutureBuilder<List<Map<String, dynamic>>>(
            future: _pending,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) return Center(child: Text(snapshot.error.toString()));
              final items = snapshot.data ?? const <Map<String, dynamic>>[];
              if (items.isEmpty) return const Center(child: Text('لا توجد إثباتات دفع بانتظار المراجعة.'));
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_message != null) Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_message!),
                  ),
                  for (final item in items)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('الدورة: ${item['courseId']}', style: Theme.of(context).textTheme.titleMedium),
                            Text('الطالب: ${item['learnerUserId']}'),
                            Text('قيمة الطلب: ${formatMinorCurrency((item['totalAmountMinor'] as num?) ?? 0, (item['currencyCode'] ?? '').toString())}'),
                            Text('طريقة الدفع: ${item['providerKey']}'),
                            if ((item['payerReference'] ?? '').toString().isNotEmpty)
                              SelectableText('مرجع الدفع: ${item['payerReference']}'),
                            if ((item['evidenceReference'] ?? '').toString().startsWith('payment-evidence:'))
                              OutlinedButton.icon(
                                onPressed: _busy ? null : () => _downloadEvidence(item),
                                icon: const Icon(Icons.download),
                                label: const Text('تنزيل إثبات الدفع'),
                              )
                            else if ((item['evidenceReference'] ?? '').toString().isNotEmpty)
                              SelectableText('مرجع الإثبات: ${item['evidenceReference']}'),
                            if ((item['learnerNote'] ?? '').toString().isNotEmpty)
                              Text('ملاحظة الطالب: ${item['learnerNote']}'),
                            const SizedBox(height: 10),
                            Wrap(
                              alignment: WrapAlignment.start,
                              spacing: 8,
                              children: [
                                FilledButton.icon(
                                  onPressed: _busy ? null : () => _review(item, true),
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: const Text('اعتماد وتفعيل التسجيل'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy ? null : () => _review(item, false),
                                  icon: const Icon(Icons.cancel_outlined),
                                  label: const Text('رفض الإثبات'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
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

  Future<void> _showLevelReview(String courseId, Map<String, dynamic> level, String token) async {
    final levelId = level['id']?.toString() ?? '';
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/$courseId/levels/$levelId'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('تعذر تحميل محتوى المستوى');
      final document = Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      final units = (document['units'] as List? ?? const []).whereType<Map>().toList();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('مراجعة محتوى: ${_localizedText(document['title']) ?? levelId}'),
            content: SizedBox(
              width: 560,
              child: ListView(
                shrinkWrap: true,
                children: [
                  Text('عدد الوحدات: ${units.length}'),
                  const SizedBox(height: 8),
                  for (final unit in units)
                    ExpansionTile(
                      title: Text(_localizedText(unit['title']) ?? unit['id']?.toString() ?? 'وحدة'),
                      children: [
                        for (final lesson in (unit['lessons'] as List? ?? const []).whereType<Map>())
                          ExpansionTile(
                            tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                            title: Text(_localizedText(lesson['title']) ?? lesson['id']?.toString() ?? 'درس'),
                            subtitle: Text(
                              '${lesson['estimatedMinutes'] ?? '—'} دقيقة • ${lesson['status'] ?? 'draft'} • ${lesson['reviewStatus'] ?? 'needs_review'}',
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final block in ((lesson['content'] as Map?)?['blocks'] as List? ?? const []).whereType<Map>())
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 10),
                                        child: SelectableText(
                                          _localizedText(block['text']) ?? block['text']?.toString() ?? '',
                                        ),
                                      ),
                                    if (((lesson['media'] as Map?)?['videos'] as List? ?? const []).isNotEmpty) ...[
                                      const Divider(),
                                      const Text('الفيديوهات', style: TextStyle(fontWeight: FontWeight.bold)),
                                      for (final media in ((lesson['media'] as Map)['videos'] as List).whereType<Map>())
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.video_library_outlined),
                                          title: Text(media['title']?.toString() ?? media['fileName']?.toString() ?? 'فيديو'),
                                          subtitle: Text(media['assetId']?.toString() ?? media['url']?.toString() ?? 'ملف فيديو مرتبط'),
                                        ),
                                    ],
                                    if (((lesson['media'] as Map?)?['pdfs'] as List? ?? const []).isNotEmpty) ...[
                                      const Divider(),
                                      const Text('ملفات PDF', style: TextStyle(fontWeight: FontWeight.bold)),
                                      for (final media in ((lesson['media'] as Map)['pdfs'] as List).whereType<Map>())
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.picture_as_pdf_outlined),
                                          title: Text(media['title']?.toString() ?? media['fileName']?.toString() ?? 'ملف PDF'),
                                          subtitle: Text(media['assetId']?.toString() ?? media['url']?.toString() ?? 'ملف مرتبط'),
                                        ),
                                    ],
                                    if ((lesson['assessmentRefs'] as List? ?? const []).isNotEmpty) ...[
                                      const Divider(),
                                      const Text('الاختبارات المرتبطة', style: TextStyle(fontWeight: FontWeight.bold)),
                                      for (final assessmentId in lesson['assessmentRefs'] as List)
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(Icons.quiz_outlined),
                                          title: Text(assessmentId.toString()),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  if ((document['assessments'] as List? ?? const []).isNotEmpty) ...[
                    const Divider(height: 28),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text('بنك الاختبارات والأسئلة', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                    for (final assessment in (document['assessments'] as List).whereType<Map>())
                      ExpansionTile(
                        leading: const Icon(Icons.quiz_outlined),
                        title: Text(_localizedText(assessment['title']) ?? assessment['id']?.toString() ?? 'اختبار'),
                        subtitle: Text(
                          '${(assessment['questions'] as List? ?? const []).length} سؤال • ${assessment['status'] ?? 'draft'} • الإصدار ${assessment['version'] ?? 1}',
                        ),
                        children: [
                          for (final question in (assessment['questions'] as List? ?? const []).whereType<Map>())
                            Card(
                              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      _localizedText(question['prompt']) ??
                                          _localizedText(question['text']) ??
                                          question['id']?.toString() ?? 'سؤال',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 6),
                                    Text('النوع: ${question['type'] ?? 'single_choice'} • الدرجة: ${question['points'] ?? 1}'),
                                    for (final option in (question['options'] as List? ?? const []).whereType<Map>())
                                      Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Row(
                                          children: [
                                            Icon(
                                              ((question['correctOptionId'] == option['id']) ||
                                                  ((question['correctOptionIds'] as List? ?? const []).contains(option['id'])))
                                                  ? Icons.check_circle
                                                  : Icons.radio_button_unchecked,
                                              size: 16,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                _localizedText(option['text']) ??
                                                    _localizedText(option['label']) ??
                                                    option['id']?.toString() ?? 'خيار',
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if ((question['correctTextAnswers'] as List? ?? const []).isNotEmpty)
                                      SelectableText(
                                        'الإجابات النصية المقبولة: ${(question['correctTextAnswers'] as List).join('، ')}',
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _reviewAndPublishCourse(Map<String, dynamic> course) async {
    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) return;
    final courseId = course['id']?.toString() ?? '';
    try {
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/$courseId'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل تفاصيل الدورة للمراجعة (HTTP ${response.statusCode})');
      }
      final document = Map<String, dynamic>.from(jsonDecode(utf8.decode(response.bodyBytes)) as Map);
      final levels = (document['levelRefs'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (!mounted) return;
      if (levels.isEmpty) {
        setState(() => _message = 'أضف مستوى واحداً على الأقل قبل اعتماد الدورة.');
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, updateDialog) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: Text('مراجعة: ${_localizedText(document['title']) ?? courseId}'),
              content: SizedBox(
                width: 520,
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    const Text('راجع محتوى كل مستوى قبل اعتماده. لا يمكن نشر الدورة حتى اعتماد جميع المستويات.'),
                    const SizedBox(height: 12),
                    for (final level in levels)
                      Card(
                        child: ListTile(
                          title: Text(_localizedText(level['title']) ?? level['id']?.toString() ?? 'مستوى'),
                          subtitle: Text('${level['status'] ?? 'draft'} • ${level['reviewStatus'] ?? 'needs_review'}'),
                          onTap: () => _showLevelReview(courseId, level, token),
                          trailing: FilledButton.tonal(
                            onPressed: level['_approvedThisSession'] == true
                                || (level['status'] == 'published' && level['reviewStatus'] == 'approved')
                                ? null
                                : () async {
                                    final levelId = level['id']?.toString() ?? '';
                                    try {
                                      final result = await http.post(
                                        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/$courseId/levels/$levelId/approve'),
                                        headers: {'Authorization': 'Bearer $token'},
                                      ).timeout(const Duration(seconds: 20));
                                      if (result.statusCode != 200) {
                                        final payload = jsonDecode(utf8.decode(result.bodyBytes));
                                        throw Exception(payload is Map ? payload['code'] ?? 'تعذر اعتماد المستوى' : 'تعذر اعتماد المستوى');
                                      }
                                      updateDialog(() {
                                        level['_approvedThisSession'] = true;
                                        level['status'] = 'published';
                                        level['reviewStatus'] = 'approved';
                                      });
                                    } catch (error) {
                                      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
                                    }
                                  },
                            child: Text(level['status'] == 'published' && level['reviewStatus'] == 'approved'
                                || level['_approvedThisSession'] == true ? 'معتمد' : 'اعتماد المستوى'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
                FilledButton.icon(
                  onPressed: levels.every((level) =>
                      (level['status'] == 'published' && level['reviewStatus'] == 'approved')
                      || level['_approvedThisSession'] == true)
                      ? () async {
                          try {
                            final result = await http.post(
                              Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/$courseId/publish'),
                              headers: {'Authorization': 'Bearer $token'},
                            ).timeout(const Duration(seconds: 20));
                            if (result.statusCode != 200) {
                              final payload = jsonDecode(utf8.decode(result.bodyBytes));
                              throw Exception(payload is Map ? payload['code'] ?? 'تعذر نشر الدورة' : 'تعذر نشر الدورة');
                            }
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) setState(() {
                              _message = 'تم اعتماد المستويات ونشر الدورة بنجاح.';
                              _catalogue = _loadCatalogue();
                            });
                          } catch (error) {
                            if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
                          }
                        }
                      : null,
                  icon: const Icon(Icons.publish_outlined),
                  label: const Text('نشر الدورة'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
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
                      child: Column(
                        children: [
                          ListTile(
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
                          if (widget.role == 'academy_admin' || widget.role == 'instructor')
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(start: 16, end: 16, bottom: 8),
                                child: OutlinedButton.icon(
                                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                    builder: (_) => CourseAuthoringPage(
                                      apiBaseUrl: apiBaseUrl,
                                      academyId: widget.academyId,
                                      courseId: course['id'].toString(),
                                      course: Map<String, dynamic>.from(course),
                                    ),
                                  )),
                                  icon: const Icon(Icons.edit_note_outlined),
                                  label: const Text('تحرير محتوى الدورة والمستويات والدروس'),
                                ),
                              ),
                            ),
                          if (widget.role == 'academy_admin' && course['status'] != 'published')
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Padding(
                                padding: const EdgeInsetsDirectional.only(start: 16, end: 16, bottom: 12),
                                child: OutlinedButton.icon(
                                  onPressed: () => _reviewAndPublishCourse(course),
                                  icon: const Icon(Icons.fact_check_outlined),
                                  label: const Text('مراجعة المستويات واعتمادها ونشر الدورة'),
                                ),
                              ),
                            ),
                        ],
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
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ManualPaymentReviewPage(academyId: widget.academyId),
                      )),
                      icon: const Icon(Icons.receipt_long_outlined),
                      label: const Text('مراجعة إثباتات الدفع وتفعيل التسجيل'),
                    ),
                    const SizedBox(height: 12),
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
  final _courseDescriptionAr = TextEditingController();
  final _courseDescriptionEn = TextEditingController();
  final _levelId = TextEditingController();
  final _levelTitleAr = TextEditingController();
  final _levelTitleEn = TextEditingController();
  final _levelDescriptionAr = TextEditingController();
  final _levelDescriptionEn = TextEditingController();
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
      _courseDescriptionAr, _courseDescriptionEn,
      _levelId, _levelTitleAr, _levelTitleEn,
      _levelDescriptionAr, _levelDescriptionEn,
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
    if ([_academyId.text, _academyAr.text, _academyEn.text].any((value) => value.trim().isEmpty)) {
      throw Exception('أدخل معرّف الأكاديمية واسمها بالعربية والإنجليزية.');
    }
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
    final email = _userEmail.text.trim();
    if (!email.contains('@') || email.startsWith('@') || email.endsWith('@')) {
      throw Exception('أدخل بريداً إلكترونياً صحيحاً.');
    }
    if (_userPassword.text.length < 12) throw Exception('كلمة المرور المؤقتة يجب ألا تقل عن 12 محرفاً.');
    if (_userAcademy.text.trim().isEmpty) throw Exception('أدخل معرّف الأكاديمية لإسناد الحساب إليها.');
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
    if (_academyId.text.trim().isEmpty || id.isEmpty ||
        _courseTitleAr.text.trim().isEmpty || _courseTitleEn.text.trim().isEmpty ||
        _courseDescriptionAr.text.trim().isEmpty || _courseDescriptionEn.text.trim().isEmpty) {
      throw Exception('أكمل معرّف الأكاديمية والدورة والعنوان والوصف باللغتين قبل إنشاء المسودة.');
    }
    final result = await _post('/api/v1/admin/academies/${_academyId.text.trim()}/courses', {
      'schemaVersion': '1.0.0',
      'documentType': 'course',
      'id': id,
      'slug': id.toLowerCase().replaceAll('_', '-'),
      'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
      'description': {'ar': _courseDescriptionAr.text.trim(), 'en': _courseDescriptionEn.text.trim()},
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
    if (_academyId.text.trim().isEmpty || _courseId.text.trim().isEmpty || levelId.isEmpty ||
        _levelTitleAr.text.trim().isEmpty || _levelTitleEn.text.trim().isEmpty ||
        _levelDescriptionAr.text.trim().isEmpty || _levelDescriptionEn.text.trim().isEmpty) {
      throw Exception('أكمل معرّفات الدورة والمستوى والعنوان والوصف باللغتين قبل إنشاء المستوى.');
    }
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
          'description': {'ar': _levelDescriptionAr.text.trim(), 'en': _levelDescriptionEn.text.trim()},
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
          appBar: AppBar(
            title: const Text('إدارة الأكاديميات والمناهج'),
            actions: [
              IconButton(
                tooltip: 'المدفوعات والاستردادات',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const MarketplaceRefundAdminPage(apiBaseUrl: apiBaseUrl),
                )),
                icon: const Icon(Icons.currency_exchange),
              ),
              IconButton(
                tooltip: 'قواعد عمولة المنصة',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CommissionRulesPage(apiBaseUrl: apiBaseUrl),
                )),
                icon: const Icon(Icons.percent_outlined),
              ),
              IconButton(
                tooltip: 'طلبات سحب المبدعين',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CreatorPayoutAdminPage(apiBaseUrl: apiBaseUrl),
                )),
                icon: const Icon(Icons.payments_outlined),
              ),
              IconButton(
                tooltip: 'طلبات اعتماد المبدعين',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CreatorWorkspaceReviewPage(apiBaseUrl: apiBaseUrl),
                )),
                icon: const Icon(Icons.co_present_outlined),
              ),
              const SizedBox(width: 8),
            ],
          ),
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
                _field(_courseDescriptionAr, 'وصف الدورة بالعربية'),
                _field(_courseDescriptionEn, 'وصف الدورة بالإنجليزية'),
                FilledButton(onPressed: _busy ? null : _createCourse, child: const Text('إنشاء دورة مسودة')),
              ]),
              _section('4. إنشاء مستوى للدورة', [
                _field(_levelId, 'معرّف المستوى'),
                _field(_levelTitleAr, 'اسم المستوى بالعربية'),
                _field(_levelTitleEn, 'اسم المستوى بالإنجليزية'),
                _field(_levelDescriptionAr, 'وصف المستوى بالعربية'),
                _field(_levelDescriptionEn, 'وصف المستوى بالإنجليزية'),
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
      final catalogue = await CatalogueService(apiBaseUrl: apiBaseUrl).load();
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
                                  _LearningMetric(label: 'دورات مكتملة', value: '${completedCourses}', icon: Icons.task_alt_outlined),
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
).hasMatch(assessmentId)
        || title.isEmpty) {
      if (mounted) setState(() => _authoringMessage = 'أدخل معرفاً صالحاً وعنواناً للاختبار.');
      return;
    }

    final document = <String, dynamic>{
      'id': assessmentId,
      'title': {'ar': title, 'en': title},
      'status': 'draft',
      'reviewStatus': 'needs_review',
      'passThresholdPercent': 70,
      'maxAttempts': maxAttempts,
      'questions': [
        {
          'id': '${assessmentId}_q1',
          'type': 'single_choice',
          'prompt': {'ar': 'اكتب نص السؤال الأول', 'en': 'Enter the first question'},
          'points': 1,
          'options': [
            {'id': 'option_a', 'text': {'ar': 'الخيار الأول', 'en': 'Option A'}},
            {'id': 'option_b', 'text': {'ar': 'الخيار الثاني', 'en': 'Option B'}},
          ],
          'correctOptionId': 'option_a',
        },
      ],
    };

    final token = await _tokenStorage.read(key: 'access_token');
    if (token == null) {
      if (mounted) setState(() => _authoringMessage = 'انتهت جلسة المدير.');
      return;
    }
    try {
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${widget.academyId}/courses/${widget.courseId}/levels/${widget.levelId}/assessments'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({
          'expectedVersion': level['version'],
          'document': document,
        }),
      ).timeout(const Duration(seconds: 20));
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        throw Exception(body is Map ? body['message'] ?? body['code'] ?? body['title'] : 'تعذر إنشاء الاختبار');
      }
      if (mounted) setState(() {
        _level = Future.value(Map<String, dynamic>.from(body as Map));
        _authoringMessage = 'تم إنشاء الاختبار. عدّل السؤال والخيارات ثم أرسل المستوى للمراجعة.';
      });
    } catch (error) {
      if (mounted) setState(() => _authoringMessage = error.toString().replaceFirst('Exception: ', ''));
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
                                    if (_canEditContent && assessments.isNotEmpty)
                                      OutlinedButton.icon(
                                        onPressed: () => _linkAssessmentsToLesson(
                                          level,
                                          Map<String, dynamic>.from(rawLesson),
                                        ),
                                        icon: const Icon(Icons.link_outlined),
                                        label: const Text('ربط الاختبارات بالدرس'),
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