import 'package:flutter/material.dart';
import '../../models/catalogue.dart';
import '../../services/catalogue_service.dart';
import '../../services/guest_mode.dart';
import '../../services/auth_service.dart';
import '../../services/home_role_access.dart';
import '../auth/auth_page.dart';
import '../auth/change_password_page.dart';
import '../auth/profile_page.dart';
import '../student/learning_dashboard_page.dart';
import '../student/orders_page.dart';
import '../admin/academy_workspace_page.dart';
import '../admin/admin_dashboard_page.dart';
import '../admin/payment_orders_page.dart';
import '../admin/reports_page.dart';
import '../instructor/instructor_workspace_page.dart';
import '../instructor/educator_credentials_page.dart';
import '../creator/creator_workspace_page.dart';
import '../creator/creator_finance_page.dart';
import '../institution/institution_workspace_page.dart';
import 'course_detail_page.dart';
import 'guest_workspace_preview_page.dart';
import 'platform_ui_catalog_page.dart';

typedef HomeCatalogueLoader = Future<Catalogue> Function();
typedef HomeCurrentUserLoader = Future<Map<String, dynamic>?> Function();
typedef HomeCreatorWorkspaceLoader = Future<bool> Function();
typedef HomeAuthPageBuilder = Widget Function(BuildContext context);

class AcademiyatHomePage extends StatefulWidget {
  const AcademiyatHomePage({
    super.key,
    this.loadCatalogue,
    this.loadCurrentUser,
    this.loadCreatorWorkspace,
    this.enableAccountCapabilityLookup = true,
    this.authPageBuilder,
  });

  final HomeCatalogueLoader? loadCatalogue;
  final HomeCurrentUserLoader? loadCurrentUser;
  final HomeCreatorWorkspaceLoader? loadCreatorWorkspace;
  final bool enableAccountCapabilityLookup;
  final HomeAuthPageBuilder? authPageBuilder;

  @override
  State<AcademiyatHomePage> createState() => _AcademiyatHomePageState();
}

class _AcademiyatHomePageState extends State<AcademiyatHomePage> {
  final _catalogueService = CatalogueService();
  final _authService = AuthService();
  Map<String, dynamic>? _currentUser;
  bool _creatorWorkspaceAvailable = false;
  bool _roleLoadFailed = false;
  HomeRoleAccess get _roleAccess => HomeRoleAccess.fromProfile(_currentUser);
  late Future<Catalogue> _catalogueFuture;
  String _searchQuery = '';
  String? _selectedAcademyId;
  String? _selectedDepartmentId;
  int _selectedIndex = 0;

  static const _departmentTitles = <String, String>{
    'leadership_administration': 'القيادي والإداري',
    'information_technology_engineering': 'المعلوماتي والهندسي',
    'education_training': 'التعليمي والتربوي',
    'vocational': 'المهني',
    'languages': 'اللغات',
    'psychology_social': 'النفسي والاجتماعي',
    'medical': 'الطبي',
    'development': 'التنموي',
  };

  static const _sections = <({String title, IconData icon, String subtitle})>[
    (title: 'الرئيسية', icon: Icons.home_outlined, subtitle: 'منصة تعليمية موحدة لجميع المراحل والتخصصات'),
    (title: 'التعليم الأساسي', icon: Icons.school_outlined, subtitle: 'المراحل والصفوف والمناهج الأساسية'),
    (title: 'التعليم الثانوي', icon: Icons.menu_book_outlined, subtitle: 'المسارات العامة والعلمية والأدبية'),
    (title: 'التعليم الجامعي', icon: Icons.account_balance_outlined, subtitle: 'الكليات والاختصاصات والبرامج الجامعية'),
    (title: 'الدورات المهنية', icon: Icons.workspace_premium_outlined, subtitle: 'التدريب والمهارات والتطوير المهني'),
  ];

  @override
  void initState() {
    super.initState();
    _catalogueFuture = _loadCatalogue();
    if (!GuestMode.isEnabled && widget.enableAccountCapabilityLookup) {
      _loadAccountCapabilities();
    }
  }

  Future<void> _loadAccountCapabilities() async {
    try {
      final user = await (widget.loadCurrentUser?.call() ??
          _authService.fetchCurrentUser());
      if (!mounted) return;
      if (user == null) {
        setState(() {
          _currentUser = null;
          _creatorWorkspaceAvailable = false;
          _roleLoadFailed = true;
        });
        return;
      }
      // Publish the authoritative role profile immediately. Creator workspace
      // discovery is optional and must never delay student/teacher/admin access.
      setState(() {
        _currentUser = user;
        _creatorWorkspaceAvailable = false;
        _roleLoadFailed = false;
      });

      var creator = false;
      try {
        creator = await (widget.loadCreatorWorkspace?.call() ??
            _authService.hasCreatorWorkspace());
      } catch (_) {
        // A creator-store outage must not hide unrelated student/teacher/admin workspaces.
      }
      if (!mounted) return;
      setState(() => _creatorWorkspaceAvailable = creator);
    } catch (_) {
      if (!mounted) return;
      setState(() => _roleLoadFailed = true);
    }
  }

  Future<Catalogue> _loadCatalogue() =>
      widget.loadCatalogue?.call() ?? _catalogueService.load();

  void _reload() {
    setState(() { _catalogueFuture = _loadCatalogue(); });
  }

  List<Map<String, dynamic>> _filterCourses(List<Map<String, dynamic>> courses) {
    final stage = switch (_selectedIndex) {
      1 => 'basic',
      2 => 'secondary',
      3 => 'university',
      4 => 'professional',
      _ => null,
    };
    String normalize(String value) => value
        .toLowerCase()
        .replaceAll(RegExp('[ً-ْٰـ]'), '')
        .replaceAll(RegExp('[إأآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    String localizedText(Object? value) {
      if (value is Map) {
        return value.values.whereType<Object>().map((item) => item.toString()).join(' ');
      }
      return value?.toString() ?? '';
    }

    final terms = normalize(_searchQuery)
        .split(' ')
        .where((term) => term.isNotEmpty)
        .toList();
    return courses.where((c) {
      if (stage != null && (c['stage'] as String?) != stage) return false;
      if (_selectedAcademyId != null && c['academyId'] != _selectedAcademyId) return false;
      if (_selectedDepartmentId != null && c['departmentId'] != _selectedDepartmentId) return false;
      if (terms.isEmpty) return true;

      final searchable = normalize([
        c['id']?.toString() ?? '',
        localizedText(c['title']),
        localizedText(c['description']),
        c['departmentId']?.toString() ?? '',
      ].join(' '));
      return terms.every(searchable.contains);
    }).toList();
  }

  Widget _authPage() => widget.authPageBuilder?.call(context) ?? const AuthPage();

  Widget _navTile(IconData icon, String title, VoidCallback onTap) {
    return ListTile(leading: Icon(icon), title: Text(title), onTap: onTap);
  }

  List<Widget> _workspaceLinks({required bool popDrawer}) {
    Future<void> go(Widget page, {bool refreshAccount = false}) async {
      if (popDrawer) Navigator.pop(context);
      final result = await Navigator.of(context).push<Object?>(
        MaterialPageRoute<Object?>(builder: (_) => page),
      );
      if (!mounted) return;
      // Authentication launched from the workspace drawer must refresh the
      // server-authoritative profile when the user signs in or leaves guest mode.
      if (refreshAccount && (result == true || !GuestMode.isEnabled)) {
        setState(() {});
        if (!GuestMode.isEnabled) await _loadAccountCapabilities();
      }
    }
    if (GuestMode.isEnabled) {
      return [
        _navTile(Icons.dashboard_customize_outlined, 'معاينة جميع الأدوار والواجهات', () => go(const GuestWorkspacePreviewPage())),
        _navTile(Icons.view_quilt_outlined, 'دليل جميع وحدات الواجهات', () => go(const PlatformUiCatalogPage())),
        _navTile(Icons.login_outlined, 'تسجيل الدخول أو إنشاء حساب', () => go(_authPage(), refreshAccount: true)),
      ];
    }
    final access = _roleAccess;
    final links = <Widget>[
      _navTile(Icons.dashboard_customize_outlined, 'استعراض النسخة التجريبية كاملة', () => go(const GuestWorkspacePreviewPage())),
      _navTile(Icons.view_quilt_outlined, 'دليل جميع وحدات الواجهات', () => go(const PlatformUiCatalogPage())),
    ];
    // Fail closed: role workspaces remain hidden until the server profile loads.
    if (_currentUser != null) {
      if (access.isStudent) {
        links.add(_navTile(Icons.school_outlined, 'لوحة التعلم', () => go(const StudentLearningPage())));
        links.add(_navTile(Icons.receipt_long_outlined, 'طلباتي / المدفوعات', () => go(const StudentOrdersPage())));
      }
      if (access.isAcademyAdmin || access.isSuperAdmin) {
        links.add(_navTile(Icons.apartment_outlined, 'مساحة الأكاديمية', () => go(const AcademyWorkspacePage())));
      }
      if (access.canOpenInstructorWorkspace) {
        links.add(_navTile(Icons.edit_note, 'مساحة المدرّس', () => go(const InstructorWorkspacePage())));
      }
      if (access.hasInstitutionWorkspace) {
        links.add(_navTile(Icons.business_outlined, 'مساحة المؤسسة', () => go(const InstitutionWorkspacePage())));
      }
      // Independent educators can create their educator profile without first
      // joining an academy; the creator workspace API requires that profile.
      links.add(_navTile(Icons.workspace_premium_outlined, 'ملف المدرّس والاعتمادات المهنية', () => go(const EducatorCredentialsPage())));
      // CreatorWorkspacePage owns first-time onboarding; finance requires an existing workspace.
      links.add(_navTile(Icons.video_camera_front_outlined, 'إنشاء مساحة منشئ أو إدارتها', () => go(const CreatorWorkspacePage())));
      if (_creatorWorkspaceAvailable) {
        links.add(_navTile(Icons.account_balance_wallet_outlined, 'الأرباح والعمولات والتسويات', () => go(const CreatorFinancePage())));
      }
      if (access.isSuperAdmin) {
        links.add(_navTile(Icons.admin_panel_settings_outlined, 'لوحة الإدارة العامة', () => go(const AdminDashboardPage())));
        links.add(_navTile(Icons.bar_chart_outlined, 'تقارير سريعة', () => go(const AdminReportsPage())));
      }
      links.add(_navTile(Icons.person_outline, 'الملف الشخصي', () => go(const ProfilePage())));
      links.add(_navTile(Icons.lock_outline, 'تغيير كلمة المرور', () => go(const ChangePasswordPage())));
    } else if (_roleLoadFailed) {
      links.add(_navTile(Icons.refresh, 'إعادة التحقق من الحساب والصلاحيات', _loadAccountCapabilities));
    }
    links.add(_navTile(Icons.account_circle_outlined, 'تسجيل الدخول', () => go(_authPage())));
    return links;
  }

  Widget _metricCard(BuildContext context, IconData icon, String value, String label) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 145),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE5EAF1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: colors.primary),
          ),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF69788C))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _welcomeBanner(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF173B68), Color(0xFF2457A7), Color(0xFF168C83)],
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'مساحة تعلّمك تبدأ من هنا',
                  style: TextStyle(color: Colors.white, fontSize: 25, height: 1.3, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'اكتشف الأكاديميات، واختر الدورات، وتابع رحلتك التعليمية من مكان واحد.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 14, height: 1.5),
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () => setState(() => _selectedIndex = 4),
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text('اكتشف الدورات'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Icon(Icons.school_rounded, color: Colors.white, size: 42),
          ),
        ],
      ),
    );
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
          title: const Text('MY ACADEMY'),
          actions: [
            IconButton(
              tooltip: 'استعراض جميع واجهات MY ACADEMY',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GuestWorkspacePreviewPage())),
              icon: const Icon(Icons.dashboard_customize_outlined),
            ),
            IconButton(
              tooltip: 'دليل جميع وحدات الواجهات',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlatformUiCatalogPage())),
              icon: const Icon(Icons.view_quilt_outlined),
            ),
            if (!GuestMode.isEnabled)
              IconButton(
                tooltip: 'الدخول كزائر واستكشاف التطبيق',
                onPressed: () => setState(GuestMode.enter),
                icon: const Icon(Icons.visibility_outlined),
              ),
            if (!GuestMode.isEnabled && _roleAccess.isStudent)
              IconButton(
                tooltip: 'لوحة التعلم',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const StudentLearningPage()),
                ),
                icon: const Icon(Icons.school_outlined),
              ),
            IconButton(
              tooltip: GuestMode.isEnabled ? 'تسجيل الدخول' : 'الملف الشخصي',
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GuestMode.isEnabled ? _authPage() : const ProfilePage(),
                  ),
                );
                if (mounted) {
                  setState(() {});
                  if (!GuestMode.isEnabled) _loadAccountCapabilities();
                }
              },
              icon: Icon(GuestMode.isEnabled ? Icons.login : Icons.account_circle_outlined),
            ),
            IconButton(tooltip: 'تحديث', onPressed: _reload, icon: const Icon(Icons.refresh)),
            const SizedBox(width: 8),
          ],
        ),
        drawer: compact
            ? Drawer(
                child: SafeArea(
                  child: ListView(
                    children: [
                      for (var i = 0; i < _sections.length; i++)
                        ListTile(
                          leading: Icon(_sections[i].icon),
                          title: Text(_sections[i].title),
                          selected: _selectedIndex == i,
                          onTap: () {
                            setState(() => _selectedIndex = i);
                            Navigator.pop(context);
                          },
                        ),
                      const Divider(),
                      ..._workspaceLinks(popDrawer: true),
                      const AboutListTile(
                        icon: Icon(Icons.info_outline),
                        applicationName: 'MY ACADEMY',
                        applicationLegalese: 'تطوير: ابراهيم زينب',
                        aboutBoxChildren: [
                          Text('منصة تعليمية متعددة الأكاديميات والمراحل والمؤسسات.'),
                        ],
                      ),
                    ],
                  ),
                ),
              )
            : null,
        body: Row(
          children: [
            if (!compact)
              SizedBox(
                width: 280,
                child: ListView(
                  children: [
                    for (var i = 0; i < _sections.length; i++)
                      ListTile(
                        leading: Icon(_sections[i].icon),
                        title: Text(_sections[i].title),
                        selected: _selectedIndex == i,
                        onTap: () => setState(() => _selectedIndex = i),
                      ),
                    const Divider(),
                    ..._workspaceLinks(popDrawer: false),
                    const AboutListTile(
                      icon: Icon(Icons.info_outline),
                      applicationName: 'MY ACADEMY',
                      applicationLegalese: 'تطوير: ابراهيم زينب',
                      aboutBoxChildren: [
                        Text('منصة تعليمية متعددة الأكاديميات والمراحل والمؤسسات.'),
                      ],
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (GuestMode.isEnabled)
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.visibility_outlined),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('أنت تتصفح أكاديميات كزائر', style: Theme.of(context).textTheme.titleMedium),
                                  const SizedBox(height: 4),
                                  const Text('يمكنك استكشاف الأكاديميات والدورات وتفاصيلها. يلزم تسجيل الدخول للتسجيل أو الشراء أو استخدام المساحات الخاصة.'),
                                  const SizedBox(height: 8),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await Navigator.of(context).push(
                                        MaterialPageRoute<void>(builder: (_) => _authPage()),
                                      );
                                      if (mounted) {
                                        setState(() {});
                                        if (!GuestMode.isEnabled) {
                                          await _loadAccountCapabilities();
                                        }
                                      }
                                    },
                                    icon: const Icon(Icons.login),
                                    label: const Text('تسجيل الدخول أو إنشاء حساب'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  _welcomeBanner(context),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(child: Text(selected.title, style: Theme.of(context).textTheme.headlineMedium)),
                      if (!compact)
                        OutlinedButton.icon(
                          onPressed: _reload,
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('تحديث المحتوى'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(selected.subtitle, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: const Color(0xFF66768A))),
                  const SizedBox(height: 18),
                  FutureBuilder<Catalogue>(
                    future: _catalogueFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()));
                      }
                      if (snapshot.hasError) {
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: [
                                const Icon(Icons.cloud_off_outlined, size: 48),
                                const SizedBox(height: 12),
                                Text('تعذر الاتصال بالخادم\n${snapshot.error}'),
                                const SizedBox(height: 12),
                                FilledButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                              ],
                            ),
                          ),
                        );
                      }
                      final catalogue = snapshot.data!;
                      final courses = _filterCourses(catalogue.courses);
                      final departmentCounts = <String, int>{
                        for (final departmentId in _departmentTitles.keys) departmentId: 0,
                      };
                      for (final course in catalogue.courses) {
                        final departmentId = course['departmentId']?.toString();
                        if (departmentId != null && departmentCounts.containsKey(departmentId)) {
                          departmentCounts.update(departmentId, (count) => count + 1);
                        }
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              _metricCard(context, Icons.apartment_outlined, catalogue.academies.length.toString(), 'أكاديمية'),
                              _metricCard(context, Icons.menu_book_outlined, catalogue.courses.length.toString(), 'دورة منشورة'),
                              _metricCard(context, Icons.filter_alt_outlined, courses.length.toString(), 'نتيجة مطابقة'),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Text('الأكاديميات (${catalogue.academies.length})', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 12),
                          if (catalogue.academies.isEmpty)
                            const Text('لا توجد أكاديميات منشورة حالياً.')
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilterChip(
                                  label: const Text('الكل'),
                                  selected: _selectedAcademyId == null,
                                  onSelected: (_) => setState(() => _selectedAcademyId = null),
                                ),
                                ...catalogue.academies.map((a) => Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FilterChip(
                                          label: Text(a.arabicTitle),
                                          selected: _selectedAcademyId == a.id,
                                          onSelected: (_) => setState(() => _selectedAcademyId = a.id),
                                        ),
                                        if (!GuestMode.isEnabled &&
                                            _currentUser != null &&
                                            _roleAccess.canManageAcademyPayments(a.id))
                                          IconButton(
                                            tooltip: 'طلبات الدفع للأكاديمية ' + a.arabicTitle,
                                            visualDensity: VisualDensity.compact,
                                            icon: const Icon(Icons.payments_outlined, size: 20),
                                            onPressed: () {
                                              Navigator.of(context).push(MaterialPageRoute<void>(
                                                builder: (_) => AcademyPaymentOrdersPage(academyId: a.id),
                                              ));
                                            },
                                          ),
                                      ],
                                    )),
                              ],
                            ),
                          if (departmentCounts.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Text('التخصصات', style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilterChip(
                                  label: const Text('كل التخصصات'),
                                  selected: _selectedDepartmentId == null,
                                  onSelected: (_) => setState(() => _selectedDepartmentId = null),
                                ),
                                ...departmentCounts.entries.map((entry) => FilterChip(
                                      label: Text('${_departmentTitles[entry.key]} (${entry.value})'),
                                      selected: _selectedDepartmentId == entry.key,
                                      onSelected: (_) => setState(() => _selectedDepartmentId =
                                          _selectedDepartmentId == entry.key ? null : entry.key),
                                    )),
                              ],
                            ),
                          ],
                          const SizedBox(height: 16),
                          TextField(
                            onChanged: (v) => setState(() => _searchQuery = v),
                            decoration: InputDecoration(
                              labelText: 'ابحث عن دورة',
                              prefixIcon: const Icon(Icons.search),
                              border: const OutlineInputBorder(),
                              suffixIcon: _searchQuery.isEmpty
                                  ? null
                                  : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(() => _searchQuery = '')),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text('الدورات المتاحة: ${courses.length}', style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 12),
                          if (courses.isEmpty)
                            const Text('لا توجد دورات مطابقة.')
                          else
                            ...courses.map((course) {
                              final title = course['title'] is Map
                                  ? (course['title']['ar'] ?? course['title']['en'] ?? course['id'])
                                  : (course['title'] ?? course['id']);
                              final academyId = course['academyId']?.toString() ?? '';
                              final courseId = course['id']?.toString() ?? '';
                              return Card(
                                elevation: 0,
                                color: Colors.white,
                                margin: const EdgeInsets.only(bottom: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: const BorderSide(color: Color(0xFFE5EAF1)),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    Navigator.of(context).push(MaterialPageRoute<void>(
                                      builder: (_) => CourseDetailPage(
                                        academyId: academyId,
                                        courseId: courseId,
                                        courseSummary: course,
                                      ),
                                    ));
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(15),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEAF1FB),
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          child: const Icon(Icons.auto_stories_rounded, color: Color(0xFF2457A7), size: 26),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(title.toString(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                              const SizedBox(height: 5),
                                              Text(
                                                'الأكاديمية: $academyId  •  رمز الدورة: $courseId',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF718096)),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.arrow_back_ios_new_rounded, size: 16, color: Color(0xFF7B899B)),
                                      ],
                                    ),
                                  ),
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
