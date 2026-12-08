import 'package:flutter/material.dart';
import 'data/course_catalog_repository.dart';
import 'models/academy_course.dart';
import 'models/education_stage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2457A6)),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      home: const AcademiyatHome(),
    );
  }
}

class AcademiyatHome extends StatefulWidget {
  const AcademiyatHome({super.key});

  @override
  State<AcademiyatHome> createState() => _AcademiyatHomeState();
}

class _AcademiyatHomeState extends State<AcademiyatHome> {
  final _repository = const CourseCatalogRepository();
  late Future<List<AcademyCourse>> _catalog;
  int _tab = 0;
  bool _arabic = true;

  @override
  void initState() {
    super.initState();
    _catalog = _repository.loadCourses();
  }

  @override
  Widget build(BuildContext context) {
    final labels = _arabic
        ? const ['الرئيسية', 'الدورات', 'المسارات']
        : const ['Home', 'Courses', 'Paths'];

    return Directionality(
      textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
      child: FutureBuilder<List<AcademyCourse>>(
        future: _catalog,
        builder: (context, snapshot) {
          final courses = snapshot.data ?? const <AcademyCourse>[];
          return Scaffold(
            appBar: AppBar(
              title: const Text('أكاديميات', style: TextStyle(fontWeight: FontWeight.w800)),
              actions: [
                IconButton(
                  tooltip: _arabic ? 'English' : 'العربية',
                  onPressed: () => setState(() => _arabic = !_arabic),
                  icon: const Icon(Icons.language),
                ),
              ],
            ),
            body: snapshot.hasError
                ? _ErrorView(
                    arabic: _arabic,
                    error: snapshot.error.toString(),
                    retry: () => setState(() => _catalog = _repository.loadCourses()),
                  )
                : IndexedStack(
                    index: _tab,
                    children: [
                      _Dashboard(
                        courses: courses,
                        arabic: _arabic,
                        loading: snapshot.connectionState == ConnectionState.waiting,
                        openCatalog: () => setState(() => _tab = 1),
                        openCourse: _showCourse,
                      ),
                      _CourseCatalog(
                        courses: courses,
                        arabic: _arabic,
                        loading: snapshot.connectionState == ConnectionState.waiting,
                        openCourse: _showCourse,
                      ),
                      _LearningPaths(arabic: _arabic),
                    ],
                  ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (index) => setState(() => _tab = index),
              destinations: [
                NavigationDestination(icon: const Icon(Icons.dashboard_outlined), label: labels[0]),
                NavigationDestination(icon: const Icon(Icons.menu_book_outlined), label: labels[1]),
                NavigationDestination(icon: const Icon(Icons.account_tree_outlined), label: labels[2]),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showCourse(AcademyCourse course) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => Directionality(
        textDirection: _arabic ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(course.titleFor(_arabic),
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(course.descriptionFor(_arabic)),
              const SizedBox(height: 18),
              _InfoLine(label: _arabic ? 'الحالة' : 'Status', value: course.statusLabel(_arabic)),
              _InfoLine(label: _arabic ? 'المرحلة' : 'Stage', value: course.stage),
              _InfoLine(label: _arabic ? 'المراجعة' : 'Review', value: course.reviewStatus),
              _InfoLine(label: _arabic ? 'المعرّف' : 'Course ID', value: course.id),
              const SizedBox(height: 12),
              Text(
                course.isPublished
                    ? (_arabic ? 'الدورة منشورة في الفهرس. سيتم ربط محتوى الدروس بمشغل التعلم في المرحلة التالية.' : 'Published in the catalogue. Lesson content will be connected to the learning player in the next phase.')
                    : (_arabic ? 'هذه الدورة مسودة داخلية، ولن تظهر للطلاب قبل مراجعتها واعتمادها ونشرها.' : 'This is an internal draft and will not be shown to learners until reviewed and published.'),
                style: const TextStyle(color: Colors.black54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.courses, required this.arabic, required this.loading, required this.openCatalog, required this.openCourse});
  final List<AcademyCourse> courses;
  final bool arabic;
  final bool loading;
  final VoidCallback openCatalog;
  final ValueChanged<AcademyCourse> openCourse;

  @override
  Widget build(BuildContext context) {
    final drafts = courses.where((c) => c.status == 'draft').length;
    final review = courses.where((c) => c.status == 'in_review').length;
    final published = courses.where((c) => c.isPublished).length;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF173B70), Color(0xFF2874B8)], begin: Alignment.topRight, end: Alignment.bottomLeft),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(arabic ? 'منصة تعليمية واحدة… فرص بلا حدود' : 'One learning platform. Limitless opportunities.',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Text(arabic ? 'تعلم من المناهج الأساسية حتى التخصصات الجامعية والمهارات المهنية.' : 'Learn from foundational curricula to university specializations and professional skills.',
                style: const TextStyle(color: Colors.white, height: 1.5)),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: openCatalog,
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF173B70)),
              child: Text(arabic ? 'استكشف الدورات' : 'Explore courses'),
            ),
          ]),
        ),
        const SizedBox(height: 22),
        Text(arabic ? 'ملخص الفهرس' : 'Catalogue overview',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        if (loading)
          const LinearProgressIndicator()
        else
          Wrap(spacing: 10, runSpacing: 10, children: [
            _Metric(arabic ? 'إجمالي الدورات' : 'Total courses', courses.length, Icons.menu_book_outlined),
            _Metric(arabic ? 'المسودات' : 'Drafts', drafts, Icons.edit_note_outlined),
            _Metric(arabic ? 'قيد المراجعة' : 'In review', review, Icons.fact_check_outlined),
          ]),
        const SizedBox(height: 22),
        Row(children: [
          Expanded(child: Text(arabic ? 'دورات من الفهرس' : 'From the catalogue',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          TextButton(onPressed: openCatalog, child: Text(arabic ? 'عرض الكل' : 'View all')),
        ]),
        for (final course in courses.take(5))
          Card(child: ListTile(
            onTap: () => openCourse(course),
            leading: const CircleAvatar(child: Icon(Icons.auto_stories_outlined)),
            title: Text(course.titleFor(arabic)),
            subtitle: Text(course.statusLabel(arabic)),
            trailing: const Icon(Icons.chevron_left),
          )),
        const SizedBox(height: 10),
        Text(arabic ? '$published دورة منشورة حالياً؛ تبقى المسودات مخفية عن الطلاب.' : '$published courses are currently published; drafts remain hidden from learners.',
            style: const TextStyle(color: Colors.black54)),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.icon);
  final String label;
  final int value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 205,
    child: Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        CircleAvatar(child: Icon(icon)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(color: Colors.black54)),
          Text(value.toString(), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        ])),
      ]),
    )),
  );
}

class _CourseCatalog extends StatefulWidget {
  const _CourseCatalog({required this.courses, required this.arabic, required this.loading, required this.openCourse});
  final List<AcademyCourse> courses;
  final bool arabic;
  final bool loading;
  final ValueChanged<AcademyCourse> openCourse;

  @override
  State<_CourseCatalog> createState() => _CourseCatalogState();
}

class _CourseCatalogState extends State<_CourseCatalog> {
  final _search = TextEditingController();
  String _filter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = widget.courses.where((course) {
      final matchesText = query.isEmpty ||
          course.titleFor(widget.arabic).toLowerCase().contains(query) ||
          course.descriptionFor(widget.arabic).toLowerCase().contains(query) ||
          course.id.toLowerCase().contains(query);
      final matchesStatus = _filter == 'all' ||
          (_filter == 'published' && course.isPublished) ||
          (_filter == 'draft' && course.status == 'draft') ||
          (_filter == 'review' && course.status == 'in_review');
      return matchesText && matchesStatus;
    }).toList(growable: false);

    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(widget.arabic ? 'استكشف الدورات' : 'Explore courses',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 14),
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: widget.arabic ? 'ابحث عن دورة أو تخصص...' : 'Search courses or subjects...',
          prefixIcon: const Icon(Icons.search),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, children: [
        _filterChip('all', widget.arabic ? 'الكل' : 'All'),
        _filterChip('published', widget.arabic ? 'منشورة' : 'Published'),
        _filterChip('review', widget.arabic ? 'قيد المراجعة' : 'In review'),
        _filterChip('draft', widget.arabic ? 'مسودات' : 'Drafts'),
      ]),
      const SizedBox(height: 14),
      if (widget.loading)
        const Center(child: CircularProgressIndicator())
      else if (visible.isEmpty)
        Center(child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(widget.arabic ? 'لا توجد دورات مطابقة.' : 'No matching courses.'),
        ))
      else
        Text(widget.arabic ? visible.length.toString() + ' دورة' : visible.length.toString() + ' courses',
            style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1050 ? 3 : constraints.maxWidth >= 650 ? 2 : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visible.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12, mainAxisExtent: 175),
          itemBuilder: (context, index) {
            final course = visible[index];
            final statusColor = course.isPublished ? Colors.green.shade700 : Colors.orange.shade800;
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => widget.openCourse(course),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const CircleAvatar(child: Icon(Icons.auto_stories_outlined)),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: statusColor.withAlpha(22), borderRadius: BorderRadius.circular(20)),
                        child: Text(course.statusLabel(widget.arabic),
                            style: TextStyle(color: statusColor, fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Text(course.titleFor(widget.arabic), maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 6),
                    Expanded(child: Text(course.descriptionFor(widget.arabic),
                        maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.black54))),
                    Text(course.stage, style: const TextStyle(fontSize: 12, color: Colors.black45)),
                  ]),
                ),
              ),
            );
          },
        );
      }),
    ]);
  }

  Widget _filterChip(String value, String label) => ChoiceChip(
    label: Text(label),
    selected: _filter == value,
    onSelected: (_) => setState(() => _filter = value),
  );
}

class _LearningPaths extends StatefulWidget {
  const _LearningPaths({required this.arabic});
  final bool arabic;

  @override
  State<_LearningPaths> createState() => _LearningPathsState();
}

class _LearningPathsState extends State<_LearningPaths> {
  late Future<List<EducationStage>> _stages;

  @override
  void initState() {
    super.initState();
    _stages = const CourseCatalogRepository().loadStages();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<EducationStage>>(
    future: _stages,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Text(widget.arabic ? 'تعذر تحميل المسارات التعليمية' : 'Could not load learning paths'));
      }
      if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
      return ListView(padding: const EdgeInsets.all(20), children: [
        Text(widget.arabic ? 'مسارات التعليم' : 'Learning paths',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        for (final stage in snapshot.data!)
          Card(child: ExpansionTile(
            leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
            title: Text(stage.titleFor(widget.arabic), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(stage.tracks.length.toString() + (widget.arabic ? ' مسارات' : ' tracks')),
            children: [
              for (final track in stage.tracks)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.chevron_left, size: 18),
                  title: Text(track.replaceAll('_', ' ')),
                ),
            ],
          )),
      ]);
    },
  );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.arabic, required this.error, required this.retry});
  final bool arabic;
  final String error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.error_outline, size: 42),
      const SizedBox(height: 12),
      Text(arabic ? 'تعذر تحميل فهرس الدورات' : 'Could not load the course catalogue'),
      const SizedBox(height: 8),
      Text(error, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: retry, icon: const Icon(Icons.refresh),
          label: Text(arabic ? 'إعادة المحاولة' : 'Retry')),
    ]),
  ));
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(children: [
      SizedBox(width: 110, child: Text(label, style: const TextStyle(color: Colors.black54))),
      Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600))),
    ]),
  );
}
