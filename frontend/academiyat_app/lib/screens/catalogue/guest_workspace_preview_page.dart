import 'package:flutter/material.dart';

/// Fully local, read-only product tour. All names, metrics, courses and lessons
/// are synthetic demo data; this screen never calls the API or changes real data.
class GuestWorkspacePreviewPage extends StatefulWidget {
  const GuestWorkspacePreviewPage({super.key});

  @override
  State<GuestWorkspacePreviewPage> createState() =>
      _GuestWorkspacePreviewPageState();
}

class _GuestWorkspacePreviewPageState extends State<GuestWorkspacePreviewPage> {
  int? _roleIndex;
  int _sectionIndex = 0;
  String? _openedLesson;

  static const _roles = <_DemoRole>[
    _DemoRole('guest', 'زائر', 'استكشف المنصة والدورات دون حساب', Icons.visibility_outlined,
        ['الرئيسية', 'الأكاديميات', 'الدورات', 'الدروس التجريبية']),
    _DemoRole('super_admin', 'المدير العام', 'إدارة المنصة والدول والأكاديميات والمستخدمين', Icons.admin_panel_settings_outlined,
        ['لوحة المؤشرات', 'الأكاديميات', 'المستخدمون والأدوار', 'طلبات الانضمام', 'المدفوعات', 'الاشتراكات والعمولات', 'التقارير', 'الإعدادات']),
    _DemoRole('academy_admin', 'مدير الأكاديمية', 'إدارة أكاديميتي وبرامجها وفريقها', Icons.apartment_outlined,
        ['لوحة الأكاديمية', 'البرامج والدورات', 'المدرسون والمدربون', 'الطلاب والتسجيلات', 'طلبات الدفع', 'العروض والأسعار', 'التقارير']),
    _DemoRole('teacher', 'المدرّس', 'إدارة الصفوف والطلاب والواجبات والاختبارات', Icons.cast_for_education_outlined,
        ['لوحة المدرّس', 'دوراتي', 'الطلاب', 'الدروس والمحتوى', 'الواجبات', 'الاختبارات والنتائج', 'الحضور والجدول']),
    _DemoRole('private_teacher', 'المدرّس الخصوصي', 'إدارة الحصص الفردية والمواعيد والطلاب', Icons.person_pin_outlined,
        ['لوحة المدرّس الخصوصي', 'طلابي', 'الحصص والمواعيد', 'البرامج الفردية', 'الواجبات والتقييم', 'الرسائل']),
    _DemoRole('trainer', 'المدرّب', 'إدارة البرامج المهنية والجلسات التدريبية', Icons.workspace_premium_outlined,
        ['لوحة المدرّب', 'البرامج التدريبية', 'المتدربون', 'الجلسات المباشرة', 'الحضور والتقييم', 'الشهادات']),
    _DemoRole('student', 'الطالب', 'متابعة التعلم والتقدم والاختبارات والشهادات', Icons.school_outlined,
        ['لوحة التعلم', 'دوراتي', 'كتالوج الدورات', 'الواجبات والاختبارات', 'التقدم والإنجاز', 'طلباتي ومدفوعاتي', 'الشهادات']),
    _DemoRole('institution', 'المؤسسة التعليمية', 'إدارة الفروع والموظفين والبرامج التعليمية', Icons.account_balance_outlined,
        ['لوحة المؤسسة', 'الفروع والأكاديميات', 'الكوادر التعليمية', 'الطلاب', 'البرامج والتسجيلات', 'المالية والتقارير']),
    _DemoRole('creator', 'صانع المحتوى', 'نشر المحتوى ومتابعة المشاهدات والأرباح', Icons.video_library_outlined,
        ['مساحة المنشئ', 'محتواي ودوراتي', 'القنوات والقوائم', 'الاختبارات', 'الإحصاءات والمشاهدات', 'الأرباح وطلبات السحب']),
    _DemoRole('parent', 'ولي الأمر', 'متابعة الأبناء والنتائج والحضور', Icons.family_restroom_outlined,
        ['لوحة ولي الأمر', 'الأبناء', 'التقدم والنتائج', 'الحضور والجدول', 'التواصل مع المدرسين']),
    _DemoRole('academic_supervisor', 'المشرف الأكاديمي', 'متابعة جودة التعليم والمناهج وأداء الكوادر', Icons.fact_check_outlined,
        ['لوحة الإشراف', 'البرامج والمناهج', 'المدرسون', 'جودة التعليم', 'الزيارات والتقييم', 'التقارير']),
    _DemoRole('admissions', 'موظف القبول والتسجيل', 'إدارة طلبات القبول والطلاب والوثائق', Icons.how_to_reg_outlined,
        ['لوحة القبول', 'طلبات التسجيل', 'ملفات الطلاب', 'الشعب والمجموعات', 'التحويلات', 'الوثائق']),
    _DemoRole('finance', 'المسؤول المالي', 'متابعة الفواتير والمدفوعات والعمولات والمستحقات', Icons.account_balance_wallet_outlined,
        ['لوحة المالية', 'الفواتير', 'المدفوعات', 'العمولات والمستحقات', 'طلبات السحب', 'التقارير المالية']),
    _DemoRole('content_moderator', 'مشرف المحتوى', 'مراجعة الدورات والدروس والبلاغات قبل النشر', Icons.fact_check_outlined,
        ['لوحة مراجعة المحتوى', 'مراجعة الدورات', 'مراجعة الدروس', 'البلاغات', 'الناشرون', 'سجل المراجعة']),
    _DemoRole('support', 'الدعم الفني وخدمة المستخدمين', 'متابعة الاستفسارات والتذاكر ومساعدة المستخدمين', Icons.support_agent_outlined,
        ['لوحة الدعم', 'تذاكر الدعم', 'المستخدمون', 'الأسئلة الشائعة', 'سجل المعالجة']),
    _DemoRole('exam_supervisor', 'مشرف الاختبارات', 'إعداد الاختبارات ومراجعة النتائج ومحاولات التقييم', Icons.quiz_outlined,
        ['لوحة الاختبارات', 'بنك الأسئلة', 'الاختبارات المنشورة', 'محاولات الطلاب', 'النتائج والتحليلات', 'اعتراضات التقييم']),
    _DemoRole('hr_manager', 'مدير الموارد البشرية', 'إدارة الكادر والعقود والمهام والتأهيل', Icons.badge_outlined,
        ['لوحة الموارد البشرية', 'ملفات الموظفين', 'المدرسون والمدربون', 'العقود والتكليفات', 'التدريب والتطوير', 'تقارير الكادر']),
    _DemoRole('certificates', 'مسؤول الشهادات', 'مراجعة الاستحقاق وإصدار الشهادات والتحقق منها', Icons.workspace_premium_outlined,
        ['لوحة الشهادات', 'طلبات الإصدار', 'الشهادات الصادرة', 'التحقق من الشهادات', 'قوالب الشهادات', 'سجل الإصدارات']),
    _DemoRole('partner', 'الشريك والجهة الراعية', 'متابعة البرامج المدعومة والمتعلمين ومؤشرات الأثر', Icons.handshake_outlined,
        ['لوحة الشراكة', 'البرامج المدعومة', 'المستفيدون', 'الميزانيات التوضيحية', 'تقارير الأثر', 'الاتفاقيات']),
  ];

  static const _courses = <_DemoCourse>[
    _DemoCourse('أساسيات الحاسوب', 'تقنية المعلومات', '12 درساً', 'مبتدئ', 0.65),
    _DemoCourse('Microsoft Word', 'تطبيقات مكتبية', '10 دروس', 'مبتدئ', 0.35),
    _DemoCourse('Excel وتحليل البيانات', 'تطبيقات مكتبية', '16 درساً', 'متوسط', 0.20),
    _DemoCourse('مبادئ البرمجة بلغة Python', 'البرمجة', '14 درساً', 'مبتدئ', 0.0),
    _DemoCourse('اللغة الإنجليزية – المستوى الأول', 'اللغات', '20 درساً', 'A1', 0.80),
    _DemoCourse('المحاسبة المالية الأساسية', 'الإدارة والأعمال', '11 درساً', 'مبتدئ', 0.0),
  ];

  static const _lessons = <_DemoLesson>[
    _DemoLesson('مقدمة إلى الحاسوب', 'أساسيات الحاسوب', 'ما الحاسوب؟ المكونات الأساسية، الفرق بين العتاد والبرمجيات.', 'الحاسوب جهاز إلكتروني يستقبل البيانات ويعالجها وفق تعليمات محددة ثم يعرض النتائج. يتكون النظام الحاسوبي من عتاد مادي مثل المعالج والذاكرة ووحدات التخزين، وبرمجيات تدير عمل هذه المكونات.'),
    _DemoLesson('التعرف على واجهة Word', 'Microsoft Word', 'الشريط، علامات التبويب، مساحة المستند، شريط الحالة.', 'تتكون واجهة Word من شريط أدوات منظم في علامات تبويب، ومنطقة تحرير المستند، وشريط حالة يعرض معلومات الصفحات واللغة والتكبير. ابدأ بإنشاء مستند جديد ثم احفظه باسم واضح.'),
    _DemoLesson('الخلايا والصيغ في Excel', 'Excel وتحليل البيانات', 'مفهوم الخلية والصف والعمود والصيغة الحسابية.', 'تتكون ورقة العمل من صفوف وأعمدة، وتقاطع الصف والعمود يسمى خلية. تبدأ الصيغة بعلامة =، مثل =SUM(B2:B6) لجمع القيم في النطاق المحدد.'),
    _DemoLesson('المتغيرات في Python', 'مبادئ البرمجة بلغة Python', 'تعريف المتغير وإسناد قيمة واستخدام أنواع البيانات.', 'المتغير اسم يشير إلى قيمة في الذاكرة. مثال: student_name = "Sara" ثم print(student_name). لا تحتاج إلى إعلان نوع المتغير مسبقاً في Python.'),
    _DemoLesson('التعريف بالنفس باللغة الإنجليزية', 'اللغة الإنجليزية – المستوى الأول', 'التحية وذكر الاسم والبلد.', 'يمكنك بدء التعارف بعبارة Hello, my name is Sara. ثم تقول I am from Syria. تدرّب على نطق الجمل ببطء وكررها في سياق محادثة قصيرة.'),
    _DemoLesson('المعادلة المحاسبية', 'المحاسبة المالية الأساسية', 'الأصول والالتزامات وحقوق الملكية.', 'تعبر المعادلة المحاسبية عن توازن المركز المالي: الأصول = الالتزامات + حقوق الملكية. كل عملية مالية تؤثر في عنصرين أو أكثر مع المحافظة على توازن المعادلة.'),
  ];

  List<String> get _sections => _roleIndex == null ? const [] : _roles[_roleIndex!].sections;

  void _chooseRole(int index) {
    setState(() {
      _roleIndex = index;
      _sectionIndex = 0;
      _openedLesson = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('MY ACADEMY · المعاينة التجريبية'),
          leading: _roleIndex == null
              ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.maybePop(context))
              : IconButton(icon: const Icon(Icons.grid_view_rounded), tooltip: 'اختيار دور آخر', onPressed: () => setState(() { _roleIndex = null; _openedLesson = null; })),
          actions: [
            IconButton(
              icon: const Icon(Icons.dashboard_customize_outlined),
              tooltip: 'دليل جميع وحدات الواجهات',
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlatformUiCatalogPage())),
            ),
            if (_roleIndex != null)
              IconButton(icon: const Icon(Icons.home_outlined), tooltip: 'الرئيسية التجريبية', onPressed: () => setState(() { _sectionIndex = 0; _openedLesson = null; })),
          ],
        ),
        body: _roleIndex == null ? _rolePicker() : _workspace(),
      ),
    );
  }

  Widget _rolePicker() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('مرحباً بك في MY ACADEMY', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('نسخة استعراضية تتيح لك التنقل بين واجهات المنصة وأدوارها دون إنشاء حساب أو تسجيل الدخول.'),
              const SizedBox(height: 12),
              const Chip(avatar: Icon(Icons.science_outlined), label: Text('وضع تجريبي · بيانات افتراضية فقط')),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        const Text('اختر طريقة الاستعراض', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _roles.length,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 340, mainAxisExtent: 118, crossAxisSpacing: 10, mainAxisSpacing: 10,
          ),
          itemBuilder: (context, index) {
            final role = _roles[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _chooseRole(index),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    CircleAvatar(radius: 25, child: Icon(role.icon)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('الدخول كـ ${role.title}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 4),
                      Text(role.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    ])),
                    const Icon(Icons.chevron_left),
                  ]),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 18),
        const Text('بيانات العرض لا تمثل حسابات أو سجلات حقيقية، ولا ترتبط بخدمات الدفع أو الخادم.', style: TextStyle(color: Colors.grey)),
      ],
    );
  }

  Widget _workspace() {
    final role = _roles[_roleIndex!];
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 780;
      final content = _openedLesson == null ? _sectionContent(role) : _lessonDetail(_openedLesson!);
      return Row(children: [
        if (!compact)
          SizedBox(width: 260, child: _navigation(role)),
        Expanded(child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Row(children: [
              const Icon(Icons.visibility_outlined, size: 19),
              const SizedBox(width: 8),
              Expanded(child: Text('أنت الآن تستعرض: ${role.title} · وضع تجريبي للقراءة والتجربة')),
              TextButton(onPressed: () => setState(() { _roleIndex = null; _openedLesson = null; }), child: const Text('تغيير الدور')),
            ]),
          ),
          if (compact)
            SizedBox(height: 58, child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < role.sections.length; i++)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(
                  label: Text(role.sections[i]), selected: _sectionIndex == i && _openedLesson == null,
                  onSelected: (_) => setState(() { _sectionIndex = i; _openedLesson = null; }),
                )),
            ])),
          Expanded(child: content),
        ])),
      ]);
    });
  }

  Widget _navigation(_DemoRole role) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
        ListTile(
          leading: CircleAvatar(child: Icon(role.icon)),
          title: Text(role.title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('حساب افتراضي للمعاينة'),
        ),
        const Divider(),
        for (var i = 0; i < role.sections.length; i++)
          ListTile(
            selected: _sectionIndex == i && _openedLesson == null,
            leading: Icon(_sectionIcon(i)),
            title: Text(role.sections[i]),
            onTap: () => setState(() { _sectionIndex = i; _openedLesson = null; }),
          ),
      ]),
    );
  }

  IconData _sectionIcon(int i) {
    const icons = [Icons.dashboard_outlined, Icons.menu_book_outlined, Icons.people_outline,
      Icons.video_library_outlined, Icons.assignment_outlined, Icons.payments_outlined,
      Icons.bar_chart_outlined, Icons.settings_outlined];
    return icons[i % icons.length];
  }

  Widget _sectionContent(_DemoRole role) {
    final section = role.sections[_sectionIndex];
    final isStudent = role.id == 'student' || role.id == 'guest';
    final isTeacher = role.id == 'teacher' || role.id == 'private_teacher' || role.id == 'trainer';
    final isAdmin = role.id == 'super_admin' || role.id == 'academy_admin' || role.id == 'institution';
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(section, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text('${role.title} · بيانات توضيحية للعرض فقط', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 16),
      _metrics(role),
      const SizedBox(height: 18),
      if (_sectionIndex == 0) ...[
        _welcomeCard(role),
        const SizedBox(height: 16),
      ],
      if (section.contains('درس') || section.contains('محتوى') || section.contains('دورة') ||
          section.contains('برامج') || section.contains('كتالوج') || section.contains('التدريب') ||
          section.contains('قنوات') || section.contains('الاختبارات'))
        _courseList(),
      if (section.contains('دوراتي') || section.contains('التقدم') || section.contains('التعلم'))
        _courseList(showProgress: true),
      if (section.contains('درس') || section.contains('واجب') || section.contains('اختبار') || section.contains('جلس'))
        _lessonList(),
      if (role.id == 'admissions' && section.contains('طلبات التسجيل')) ...[
        const SizedBox(height: 16),
        const _DemoRegistrationForm(),
      ],
      if (section.contains('طلاب') || section.contains('متدرب') || section.contains('أبناء') ||
          section.contains('مدرسون') || section.contains('كوادر') || section.contains('مستخدمون'))
        _peopleList(),
      if (section.contains('دفع') || section.contains('مالية') || section.contains('أرباح') ||
          section.contains('اشتراك') || section.contains('عمول'))
        _paymentsList(),
      if (section.contains('تقرير') || section.contains('إحصاء') || section.contains('نتائج') ||
          section.contains('إنجاز') || section.contains('حضور'))
        _reportPanel(),
      if (isStudent && _sectionIndex == 0) _lessonList(),
      if (isTeacher && _sectionIndex == 0) _peopleList(),
      if (isAdmin && _sectionIndex == 0) ...[_peopleList(), _paymentsList()],
      if (role.id == 'parent' && _sectionIndex == 0) _peopleList(),
      if (_sectionIndex > 0 && !section.contains('دورة') && !section.contains('درس') &&
          !section.contains('طلاب') && !section.contains('مدرس') && !section.contains('دفع') &&
          !section.contains('مالية') && !section.contains('ربح') && !section.contains('تقرير') &&
          !section.contains('نتائج') && !section.contains('حضور') && !section.contains('محتوى') &&
          !section.contains('اختبار') && !section.contains('جلس') && !section.contains('برامج') &&
          !section.contains('اشتراك') && !section.contains('قنوات') && !section.contains('أبناء'))
        _genericRecords(section),
      const SizedBox(height: 20),
      const Center(child: Text('هذه شاشة محاكاة ببيانات اصطناعية — لا يتم حفظ أي تغيير.', style: TextStyle(color: Colors.grey))),
    ]);
  }

  Widget _metrics(_DemoRole role) {
    final values = role.id == 'student'
        ? const [('دوراتي', '4', Icons.menu_book_outlined), ('إنجازي', '68%', Icons.trending_up), ('شهاداتي', '2', Icons.workspace_premium_outlined)]
        : role.id == 'teacher' || role.id == 'trainer' || role.id == 'private_teacher'
            ? const [('البرامج', '8', Icons.menu_book_outlined), ('الطلاب', '126', Icons.people_outline), ('التقييم', '4.8', Icons.star_outline)]
            : const [('الأكاديميات', '12', Icons.apartment_outlined), ('المستخدمون', '2,480', Icons.people_outline), ('الطلبات', '34', Icons.receipt_long_outlined)];
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final item in values)
        SizedBox(width: 155, child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(item.$3, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          Text(item.$2, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          Text(item.$1, style: Theme.of(context).textTheme.bodySmall),
        ])))),
    ]);
  }

  Widget _welcomeCard(_DemoRole role) => Card(
    child: ListTile(
      leading: CircleAvatar(child: Icon(role.icon)),
      title: Text('أهلاً بك في مساحة ${role.title}'),
      subtitle: Text(role.description),
      trailing: const Chip(label: Text('DEMO')),
    ),
  );

  Widget _courseList({bool showProgress = false}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(showProgress ? 'متابعة التعلم' : 'الدورات والبرامج التجريبية', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      for (final course in _courses)
        Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.menu_book_outlined)),
          title: Text(course.title),
          subtitle: Text('${course.category} · ${course.lessons} · ${course.level}'),
          trailing: showProgress ? SizedBox(width: 58, child: Text('${(course.progress * 100).round()}%')) : const Icon(Icons.chevron_left),
          onTap: () => setState(() => _openedLesson = course.title),
        )),
    ],
  );

  Widget _lessonList() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('مكتبة الدروس الافتراضية', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    for (final lesson in _lessons)
      Card(child: ListTile(
        leading: const Icon(Icons.play_circle_outline),
        title: Text(lesson.title),
        subtitle: Text('${lesson.course} · درس تجريبي'),
        trailing: const Icon(Icons.chevron_left),
        onTap: () => setState(() => _openedLesson = lesson.title),
      )),
  ]);

  Widget _lessonDetail(String title) {
    final lesson = _lessons.firstWhere((l) => l.title == title || l.course == title, orElse: () => _lessons.first);
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text(lesson.title, style: Theme.of(context).textTheme.headlineSmall),
      Text('${lesson.course} · محتوى تعليمي افتراضي'),
      const SizedBox(height: 16),
      Card(child: Container(
        height: 170, alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Theme.of(context).colorScheme.primaryContainer),
        child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.play_circle_fill, size: 64),
          SizedBox(height: 8),
          Text('مشغل فيديو تجريبي · لا يوجد بث فعلي'),
        ]),
      )),
      const SizedBox(height: 16),
      const Text('أهداف الدرس', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      Text(lesson.summary),
      const SizedBox(height: 16),
      const Text('شرح الدرس', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(lesson.body, style: const TextStyle(height: 1.7)))),
      const SizedBox(height: 16),
      const Text('اختبر فهمك', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      const _DemoQuiz(),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: () => setState(() => _openedLesson = null), icon: const Icon(Icons.arrow_forward), label: const Text('العودة إلى الواجهة')),
    ]);
  }

  void _showDemoDetails(String title, String subtitle) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text('$subtitle\n\nهذه تفاصيل افتراضية للمعاينة فقط. لا يتم إرسال بيانات أو تعديل سجلات حقيقية.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق')),
        ],
      ),
    );
  }

  Widget _peopleList() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('سجلات أشخاص افتراضية', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    for (final p in const [('سارة أحمد', 'نشط · الصف الثالث'), ('محمد خالد', 'نشط · دورة Excel'), ('ليان عمر', 'بانتظار المراجعة'), ('أحمد يوسف', 'نشط · مدرّس')])
      Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.person_outline)), title: Text(p.$1), subtitle: Text(p.$2), trailing: const Icon(Icons.more_horiz), onTap: () => _showDemoDetails(p.$1, p.$2))),
  ]);

  Widget _paymentsList() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('حركات مالية افتراضية', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    for (final p in const [('طلب شراء دورة Excel', '25.00 USD', 'قيد المراجعة'), ('اشتراك أكاديمية تجريبي', '120.00 USD', 'مدفوع'), ('طلب سحب صانع محتوى', '45.00 USD', 'بانتظار المعالجة')])
      Card(child: ListTile(leading: const Icon(Icons.receipt_long_outlined), title: Text(p.$1), subtitle: Text(p.$3), trailing: Text(p.$2), onTap: () => _showDemoDetails(p.$1, '${p.$2} · ${p.$3}'))),
  ]);

  Widget _reportPanel() => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    const Text('ملخص الأداء التجريبي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 12),
    for (final v in const [('إكمال البرامج', 0.78), ('رضا المتعلمين', 0.91), ('الحضور', 0.84)])
      Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v.$1), const SizedBox(height: 5), LinearProgressIndicator(value: v.$2),
      ])),
  ])));

  Widget _genericRecords(String title) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('عناصر ${title} التجريبية', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    for (final item in ['إعدادات عامة', 'إدارة الطلبات', 'المراجعة والموافقة', 'الأرشيف والسجل'])
      Card(child: ListTile(leading: const Icon(Icons.folder_open_outlined), title: Text(item), subtitle: const Text('عنصر افتراضي للمعاينة'), trailing: const Icon(Icons.chevron_left), onTap: () => _showDemoDetails(item, 'قسم من واجهة ' + title))),
  ]);
}

class _DemoRole {
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final List<String> sections;
  const _DemoRole(this.id, this.title, this.description, this.icon, this.sections);
}

class _DemoCourse {
  final String title;
  final String category;
  final String lessons;
  final String level;
  final double progress;
  const _DemoCourse(this.title, this.category, this.lessons, this.level, this.progress);
}

class _DemoLesson {
  final String title;
  final String course;
  final String summary;
  final String body;
  const _DemoLesson(this.title, this.course, this.summary, this.body);
}

class _DemoRegistrationForm extends StatefulWidget {
  const _DemoRegistrationForm();
  @override
  State<_DemoRegistrationForm> createState() => _DemoRegistrationFormState();
}

class _DemoRegistrationFormState extends State<_DemoRegistrationForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  bool _consent = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_consent) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('يرجى الموافقة على شروط الطلب التجريبي.')));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('اكتمل الإرسال التجريبي'),
        content: Text('تم تجهيز طلب ' + _nameController.text.trim() + ' محلياً للمعاينة. لم تُرسل أي بيانات إلى الخادم.'),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إغلاق'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('نموذج تسجيل تجريبي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text('اختبر التحقق من الحقول والإرسال المحلي دون إنشاء حساب حقيقي.'),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('demo-registration-name'),
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'الاسم الكامل', border: OutlineInputBorder()),
              textInputAction: TextInputAction.next,
              validator: (value) => value == null || value.trim().length < 2 ? 'أدخل اسماً صحيحاً' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('demo-registration-email'),
              controller: _emailController,
              decoration: const InputDecoration(labelText: 'البريد الإلكتروني', border: OutlineInputBorder()),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              validator: (value) {
                final email = value?.trim() ?? '';
                final at = email.indexOf('@');
                final dot = email.lastIndexOf('.');
                return at > 0 && dot > at + 1 && dot < email.length - 1 ? null : 'أدخل بريداً إلكترونياً صحيحاً';
              },
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _consent,
              onChanged: (value) => setState(() => _consent = value ?? false),
              title: const Text('أوافق على إرسال طلب تجريبي محلي'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.send_outlined),
                label: const Text('إرسال طلب التسجيل التجريبي'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DemoQuiz extends StatefulWidget {
  const _DemoQuiz();
  @override
  State<_DemoQuiz> createState() => _DemoQuizState();
}

class _DemoQuizState extends State<_DemoQuiz> {
  String? _answer;
  bool _checked = false;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('ما الجزء الذي ينفذ التعليمات ويعالج البيانات؟'),
      for (final option in const ['الشاشة', 'وحدة المعالجة المركزية', 'لوحة المفاتيح'])
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          title: Text(option),
          value: option,
          groupValue: _answer,
          onChanged: (value) => setState(() { _answer = value; _checked = false; }),
        ),
      FilledButton(
        onPressed: _answer == null ? null : () => setState(() => _checked = true),
        child: const Text('تحقق من الإجابة'),
      ),
      if (_checked)
        Text(
          _answer == 'وحدة المعالجة المركزية' ? 'إجابة صحيحة! (نتيجة افتراضية)' : 'حاول مرة أخرى. الإجابة الصحيحة: وحدة المعالجة المركزية.',
          style: TextStyle(color: _answer == 'وحدة المعالجة المركزية' ? Colors.green : Colors.deepOrange),
        ),
    ],
  )));
}


/// UI-first catalogue of remaining platform modules. All interactions are local.
class PlatformUiCatalogPage extends StatefulWidget {
  const PlatformUiCatalogPage({super.key});
  @override
  State<PlatformUiCatalogPage> createState() => _PlatformUiCatalogPageState();
}

class _PlatformUiCatalogPageState extends State<PlatformUiCatalogPage> {
  final _search = TextEditingController();
  String _category = 'الكل';

  static const _modules = <_UiModule>[
    _UiModule('الحسابات والهوية', 'التحقق من البريد الإلكتروني', 'حالة التحقق وإعادة إرسال رسالة التأكيد', Icons.mark_email_read_outlined, ['البريد الإلكتروني', 'حالة التحقق', 'إعادة إرسال الرسالة']),
    _UiModule('الحسابات والهوية', 'استعادة كلمة المرور', 'طلب إعادة التعيين وتأكيد كلمة المرور الجديدة', Icons.lock_reset_outlined, ['البريد الإلكتروني', 'رمز التحقق', 'كلمة المرور الجديدة']),
    _UiModule('الحسابات والهوية', 'الموافقات والدعوات', 'قبول دعوات الأكاديميات ومراجعة طلبات الانضمام', Icons.mail_outline, ['الدعوات الواردة', 'طلبات الانضمام', 'حالة الموافقة']),
    _UiModule('الحسابات والهوية', 'التسجيل وإنشاء حساب', 'اختيار نوع الحساب وإدخال البيانات والموافقة على الشروط', Icons.person_add_alt_outlined, ['الاسم الكامل', 'البريد الإلكتروني', 'كلمة المرور', 'نوع الحساب']),
    _UiModule('الحسابات والهوية', 'حالة الجلسة والوصول', 'عرض انتهاء الجلسة وحالات منع الوصول وإعادة المحاولة', Icons.security_outlined, ['حالة الجلسة', 'سبب المنع', 'الإجراء التالي']),
    _UiModule('الحسابات والهوية', 'طلبات الانضمام للأكاديميات', 'متابعة طلبات الطلاب والمدرسين وموافقة الإدارة', Icons.fact_check_outlined, ['اسم المتقدم', 'الأكاديمية المطلوبة', 'حالة الطلب']),
    _UiModule('الطالب والتعلم', 'الواجبات والمهام', 'قائمة الواجبات ومواعيد التسليم وحالة التصحيح', Icons.assignment_outlined, ['الواجبات المطلوبة', 'قيد التصحيح', 'المكتملة']),
    _UiModule('الطالب والتعلم', 'الجدول والحضور', 'المواعيد والجلسات والحضور والغياب', Icons.calendar_month_outlined, ['جدول الأسبوع', 'الجلسات القادمة', 'سجل الحضور']),
    _UiModule('الطالب والتعلم', 'الشهادات والإنجازات', 'الشهادات المكتسبة والتحقق من صحتها', Icons.workspace_premium_outlined, ['شهاداتي', 'إنجازاتي', 'التحقق من شهادة']),
    _UiModule('المدرس والمدرب', 'بنك الأسئلة', 'إنشاء الأسئلة وتصنيفها وإضافتها للاختبارات', Icons.quiz_outlined, ['اختيار المقرر', 'تصنيف الأسئلة', 'إضافة سؤال']),
    _UiModule('المدرس والمدرب', 'إدارة الواجبات', 'إنشاء واجب وتحديد الموعد والدرجة', Icons.edit_note_outlined, ['عنوان الواجب', 'الوصف والتعليمات', 'موعد التسليم']),
    _UiModule('المدرس والمدرب', 'الجدول والجلسات', 'تنظيم الحصص الفردية والجماعية', Icons.event_available_outlined, ['عنوان الجلسة', 'التاريخ والوقت', 'رابط الاجتماع']),
    _UiModule('المدرس والمدرب', 'تقييم المتعلمين', 'عرض الأداء وإضافة الملاحظات والتقييم', Icons.fact_check_outlined, ['اسم المتعلم', 'الدرجة', 'ملاحظات المدرس']),
    _UiModule('الأكاديميات والمؤسسات', 'إدارة الفروع', 'الفروع والمراكز والقاعات التابعة للمؤسسة', Icons.location_city_outlined, ['اسم الفرع', 'المدينة', 'حالة الفرع']),
    _UiModule('الأكاديميات والمؤسسات', 'الشعب والمجموعات', 'توزيع الطلاب على الشعب والمجموعات', Icons.groups_outlined, ['اسم الشعبة', 'المقرر', 'عدد المقاعد']),
    _UiModule('الأكاديميات والمؤسسات', 'العروض والخصومات', 'إعداد أسعار البرامج والعروض الترويجية', Icons.sell_outlined, ['اسم العرض', 'نسبة الخصم', 'تاريخ الانتهاء']),
    _UiModule('السوق والمنشئون', 'واجهة المتجر العام', 'صفحة عامة لعرض الأكاديميات والمدرسين والدورات', Icons.storefront_outlined, ['الأكاديميات المميزة', 'المدرسون', 'الدورات المنشورة']),
    _UiModule('السوق والمنشئون', 'الملف العام للأكاديمية والمدرس', 'صفحات تعريفية عامة تعرض الخبرات والدورات والتقييمات', Icons.account_box_outlined, ['الصورة والتعريف', 'الخبرات والتخصصات', 'الدورات والتقييمات']),
    _UiModule('السوق والمنشئون', 'مراجعة الدورات والنشر', 'مراجعة محتوى الدورة واعتمادها قبل ظهورها في المتجر', Icons.fact_check_outlined, ['الدورات المرسلة', 'ملاحظات المراجع', 'قرار النشر']),
    _UiModule('السوق والمنشئون', 'مكتبة الوسائط', 'إدارة ملفات الدروس والصور والمرفقات', Icons.perm_media_outlined, ['الملفات', 'التصنيفات', 'مساحة التخزين']),
    _UiModule('السوق والمنشئون', 'طلبات السحب', 'عرض الأرباح وطلبات صرف المستحقات', Icons.account_balance_wallet_outlined, ['الرصيد المتاح', 'المبلغ المطلوب', 'طريقة الاستلام']),
    _UiModule('المالية والمدفوعات', 'المحفظة والرصيد', 'حركة الرصيد والإيداعات والتسويات', Icons.account_balance_outlined, ['الرصيد الحالي', 'آخر الحركات', 'إضافة حركة تجريبية']),
    _UiModule('المالية والمدفوعات', 'الفواتير والإيصالات', 'تفاصيل الفاتورة والطباعة وحالة السداد', Icons.receipt_long_outlined, ['رقم الفاتورة', 'تاريخ الإصدار', 'حالة السداد']),
    _UiModule('المالية والمدفوعات', 'طرق الدفع', 'بطاقة أو رصيد أو دفع يدوي لدى المؤسسة', Icons.payment_outlined, ['بطاقة مصرفية', 'رصيد الحساب', 'دفع لدى المؤسسة']),
    _UiModule('الإدارة والحوكمة', 'الدول والعملات', 'إعداد البلدان والعملات واللغة الافتراضية', Icons.public_outlined, ['الدولة', 'العملة', 'اللغة']),
    _UiModule('الإدارة والحوكمة', 'الأدوار والصلاحيات', 'مراجعة صلاحيات كل دور ونطاق الوصول', Icons.admin_panel_settings_outlined, ['اسم الدور', 'نطاق الصلاحية', 'الوصول إلى الأقسام']),
    _UiModule('الإدارة والحوكمة', 'سجل التدقيق', 'متابعة تغييرات المستخدمين والإجراءات الإدارية', Icons.history_outlined, ['نوع الإجراء', 'المستخدم', 'التاريخ']),
    _UiModule('الإدارة والحوكمة', 'تقارير الإيرادات والعمولات', 'ملخص دخل المنصة وحصص الأكاديميات والمنشئين', Icons.analytics_outlined, ['الفترة الزمنية', 'إجمالي الإيرادات', 'العمولات والمستحقات']),
    _UiModule('الإدارة والحوكمة', 'الإشعارات والتنبيهات', 'مركز إشعارات الحساب والمنصة', Icons.notifications_active_outlined, ['إشعارات الحساب', 'إشعارات الدورات', 'إعدادات التنبيه']),
    _UiModule('الدعم والمعلومات', 'مركز المساعدة', 'الأسئلة الشائعة وطلبات الدعم الفني', Icons.help_outline, ['البحث في المساعدة', 'الأسئلة الشائعة', 'فتح تذكرة']),
    _UiModule('الدعم والمعلومات', 'تواصل معنا', 'قنوات التواصل وإرسال رسالة لفريق المنصة', Icons.contact_support_outlined, ['الاسم', 'البريد الإلكتروني', 'موضوع الرسالة']),
    _UiModule('الدعم والمعلومات', 'الشروط والخصوصية', 'عرض السياسات القانونية وإعدادات الخصوصية', Icons.policy_outlined, ['شروط الاستخدام', 'سياسة الخصوصية', 'الموافقة']),
    _UiModule('الدعم والمعلومات', 'إعدادات الحساب', 'اللغة والمظهر والتنبيهات وتفضيلات المستخدم', Icons.tune_outlined, ['لغة الواجهة', 'المظهر', 'التنبيهات']),
  ];

  List<String> get _categories => ['الكل', ..._modules.map((m) => m.category).toSet()];
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = _modules.where((m) => (_category == 'الكل' || m.category == _category) &&
      (query.isEmpty || m.title.toLowerCase().contains(query) || m.description.toLowerCase().contains(query) || m.category.toLowerCase().contains(query))).toList();
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('دليل واجهات MY ACADEMY')),
      body: LayoutBuilder(builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1150 ? 3 : constraints.maxWidth >= 700 ? 2 : 1;
        return ListView(padding: const EdgeInsets.all(20), children: [
          Card(color: Theme.of(context).colorScheme.primaryContainer, child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('استعراض وحدات المنصة', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            const Text('واجهات عرض أولية ببيانات محلية لاستكمال تجربة الشاشات قبل ربطها بالخادم.'),
            const SizedBox(height: 10),
            Text('${_modules.length} وحدة واجهة · ${_categories.length - 1} مجموعات', style: const TextStyle(fontWeight: FontWeight.bold)),
          ]))),
          const SizedBox(height: 14),
          TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'ابحث عن واجهة أو قسم', prefixIcon: Icon(Icons.search), border: OutlineInputBorder())),
          const SizedBox(height: 12),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: _categories.map((c) => Padding(padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(label: Text(c), selected: _category == c, onSelected: (_) => setState(() => _category = c)))).toList())),
          const SizedBox(height: 14),
          if (visible.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(30), child: Text('لا توجد واجهات مطابقة للبحث.')))
          else GridView.builder(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), itemCount: visible.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12, mainAxisExtent: 154),
            itemBuilder: (context, index) {
              final module = visible[index];
              return Card(clipBehavior: Clip.antiAlias, child: InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _ModulePreviewPage(module: module))),
                child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [CircleAvatar(child: Icon(module.icon)), const Spacer(), const Icon(Icons.open_in_new, size: 18)]),
                  const SizedBox(height: 10), Text(module.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4), Text(module.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                  const Spacer(), Text(module.category, style: Theme.of(context).textTheme.labelSmall),
                ])),
              ));
            }),
        ]);
      }),
    ));
  }
}

class _ModulePreviewPage extends StatefulWidget {
  const _ModulePreviewPage({required this.module});
  final _UiModule module;
  @override
  State<_ModulePreviewPage> createState() => _ModulePreviewPageState();
}

class _ModulePreviewPageState extends State<_ModulePreviewPage> {
  final _formKey = GlobalKey<FormState>();
  final _recordSearch = TextEditingController();
  late final List<TextEditingController> _controllers;
  late final List<String> _records;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(widget.module.fields.length, (_) => TextEditingController());
    _records = List<String>.from(_sampleRecords(widget.module.title));
  }

  @override
  void dispose() {
    _recordSearch.dispose();
    for (final controller in _controllers) { controller.dispose(); }
    super.dispose();
  }

  Future<void> _addRecord() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('إضافة إلى ${widget.module.title}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'اسم أو وصف السجل', border: OutlineInputBorder()),
          onSubmitted: (_) => Navigator.pop(dialogContext, controller.text.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('إضافة')),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || value == null || value.isEmpty) return;
    setState(() { _records.insert(0, value); _saved = false; });
  }

  void _removeRecord(String record) {
    setState(() => _records.remove(record));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم الحذف من بيانات المعاينة المحلية فقط.')));
  }

  static List<String> _sampleRecords(String title) {
    const samples = <String, List<String>>{
      'التحقق من البريد الإلكتروني': ['student.demo@example.com · تم التحقق', 'teacher.demo@example.com · بانتظار التحقق'],
      'استعادة كلمة المرور': ['طلب #RP-104 · قيد المعالجة', 'طلب #RP-103 · مكتمل'],
      'الموافقات والدعوات': ['دعوة مدرس رياضيات · بانتظار القبول', 'طلب انضمام أكاديمية الشام · جديد'],
      'التسجيل وإنشاء حساب': ['حساب طالب تجريبي · بانتظار التفعيل', 'حساب مدرس تجريبي · يحتاج موافقة'],
      'حالة الجلسة والوصول': ['الجلسة نشطة · دخول تجريبي', 'طلب دخول مرفوض · صلاحية غير متاحة'],
      'طلبات الانضمام للأكاديميات': ['محمد علي · أكاديمية التقنية · جديد'],
      'الواجبات والمهام': ['واجب أساسيات الحاسوب · التسليم غداً', 'تمارين الوحدة الثانية · تم التسليم'],
      'الجدول والحضور': ['الأحد 10:00 · برمجة Flutter', 'الثلاثاء 12:00 · المحاسبة'],
      'الشهادات والإنجازات': ['شهادة ICDL التمهيدية · مكتملة', 'إنجاز 10 دروس · 80%'],
      'بنك الأسئلة': ['ما وظيفة وحدة المعالجة المركزية؟ · اختيار متعدد', 'عرّف المتغير في البرمجة · قصير'],
      'إدارة الواجبات': ['تطبيق عملي على Excel · 20 درجة', 'مشروع واجهة Flutter · 30 درجة'],
      'الجدول والجلسات': ['جلسة مباشرة · اليوم 16:00', 'مراجعة فردية · غداً 11:30'],
      'تقييم المتعلمين': ['أحمد محمد · 88/100', 'سارة خالد · 94/100'],
      'إدارة الفروع': ['الفرع الرئيسي · دمشق', 'فرع التدريب · حلب'],
      'الشعب والمجموعات': ['مجموعة Flutter A · 18 طالباً', 'شعبة المحاسبة B · 22 طالباً'],
      'العروض والخصومات': ['خصم التسجيل المبكر · 15%', 'عرض دورة اللغة الإنجليزية · 10%'],
      'واجهة المتجر العام': ['أكاديمية التقنية · 12 دورة', 'مدرس اللغة الإنجليزية · 4 برامج'],
      'الملف العام للأكاديمية والمدرس': ['أكاديمية التقنية · 4.8/5', 'مدرس رياضيات · 8 سنوات خبرة'],
      'مراجعة الدورات والنشر': ['دورة Python للمبتدئين · بانتظار المراجعة'],
      'مكتبة الوسائط': ['intro-flutter.mp4 · فيديو', 'lesson-01.pdf · مستند'],
      'طلبات السحب': ['طلب سحب #PO-204 · قيد المراجعة', 'طلب سحب #PO-203 · مكتمل'],
      'المحفظة والرصيد': ['إيداع تجريبي · +50.00', 'شراء دورة · -20.00'],
      'الفواتير والإيصالات': ['INV-2026-104 · مدفوعة', 'INV-2026-103 · بانتظار الدفع'],
      'طرق الدفع': ['الدفع بالبطاقة · متاح', 'الدفع لدى المؤسسة · متاح'],
      'الدول والعملات': ['المملكة المتحدة · GBP', 'سوريا · SYP'],
      'الأدوار والصلاحيات': ['مدير الأكاديمية · إدارة الأكاديمية', 'مدرس · إدارة محتوى مقرراته'],
      'سجل التدقيق': ['تحديث بيانات دورة · المدير العام', 'إضافة مدرس · مدير الأكاديمية'],
      'تقارير الإيرادات والعمولات': ['إيرادات الشهر · 12,450', 'عمولات المنشئين · 2,180'],
      'الإشعارات والتنبيهات': ['تم تسجيلك في دورة جديدة', 'موعد جلستك المباشرة غداً'],
      'مركز المساعدة': ['كيف أسجل في دورة؟', 'كيف أحصل على الشهادة؟'],
      'تواصل معنا': ['استفسار عن التسجيل · جديد', 'مشكلة في مشاهدة درس · قيد المتابعة'],
      'الشروط والخصوصية': ['شروط الاستخدام · الإصدار 1.0', 'سياسة الخصوصية · الإصدار 1.0'],
      'إعدادات الحساب': ['لغة الواجهة · العربية', 'المظهر · تلقائي'],
    };
    return samples[title] ?? ['سجل تجريبي أول', 'سجل تجريبي ثانٍ'];
  }

  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(appBar: AppBar(title: Text(module.title)),
      body: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final form = Card(child: Padding(padding: const EdgeInsets.all(18), child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('نموذج الواجهة', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6), const Text('تفاعل محلي للمعاينة فقط؛ لن يتم حفظ البيانات في حساب أو قاعدة بيانات.'),
          const SizedBox(height: 14),
          for (var i = 0; i < module.fields.length; i++) ...[
            TextFormField(controller: _controllers[i], decoration: InputDecoration(labelText: module.fields[i], border: const OutlineInputBorder()),
              validator: (value) => value == null || value.trim().isEmpty ? 'هذا الحقل مطلوب في المعاينة' : null),
            const SizedBox(height: 12),
          ],
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () { if (!_formKey.currentState!.validate()) return; setState(() => _saved = true); },
            icon: const Icon(Icons.check_circle_outline), label: const Text('حفظ تجريبي محلي'))),
          if (_saved) ...[const SizedBox(height: 12), const Text('تم حفظ البيانات في حالة الشاشة الحالية فقط. لم يتم إرسال أي شيء إلى الخادم.', style: TextStyle(color: Colors.green))],
        ]))));
        final overview = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Card(color: Theme.of(context).colorScheme.secondaryContainer, child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(module.icon, size: 34), const SizedBox(height: 8), Text(module.title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6), Text(module.description), const SizedBox(height: 8), const Chip(avatar: Icon(Icons.science_outlined), label: Text('واجهة تجريبية')),
          ]))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('سجلات تجريبية', style: Theme.of(context).textTheme.titleMedium)),
            TextButton.icon(onPressed: _addRecord, icon: const Icon(Icons.add), label: const Text('إضافة سجل')),
          ]),
          TextField(
            key: const ValueKey('module-record-search'),
            controller: _recordSearch,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'ابحث ضمن السجلات', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          if (_records.where((r) => r.contains(_recordSearch.text.trim())).isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد سجلات مطابقة.')))
          else
            for (final record in _records.where((r) => r.contains(_recordSearch.text.trim())))
              Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.description_outlined)),
                title: Text(record),
                trailing: IconButton(tooltip: 'حذف من المعاينة', icon: const Icon(Icons.delete_outline), onPressed: () => _removeRecord(record)),
              )),
          const SizedBox(height: 12),
          Text('أقسام الواجهة', style: Theme.of(context).textTheme.titleMedium),
          for (final field in module.fields)
            Card(child: ListTile(leading: const Icon(Icons.view_list_outlined), title: Text(field), subtitle: const Text('قسم جاهز للربط في المرحلة التالية.'))),
        ]);
        return SingleChildScrollView(padding: const EdgeInsets.all(18), child: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: overview), const SizedBox(width: 16), Expanded(child: form)])
          : Column(children: [overview, const SizedBox(height: 14), form]));
      }),
    ));
  }
}

class _UiModule {
  const _UiModule(this.category, this.title, this.description, this.icon, this.fields);
  final String category;
  final String title;
  final String description;
  final IconData icon;
  final List<String> fields;
}
