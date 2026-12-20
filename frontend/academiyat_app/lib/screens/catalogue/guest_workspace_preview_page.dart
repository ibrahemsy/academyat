import 'package:flutter/material.dart';

import 'platform_ui_catalog_page.dart';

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
          child: const Padding(
            padding: EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('مرحباً بك في MY ACADEMY', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text('نسخة استعراضية تتيح لك التنقل بين واجهات المنصة وأدوارها دون إنشاء حساب أو تسجيل الدخول.'),
              SizedBox(height: 12),
              Chip(avatar: Icon(Icons.science_outlined), label: Text('وضع تجريبي · بيانات افتراضية فقط')),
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
            // Keep one full-width column on phones so role descriptions have
            // enough horizontal room and never force the card to overflow.
            maxCrossAxisExtent: 420,
            mainAxisExtent: 132,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemBuilder: (context, index) {
            final role = _roles[index];
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('guest-role-entry-${role.id}'),
                onTap: () => _chooseRole(index),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    CircleAvatar(radius: 23, child: Icon(role.icon)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('الدخول كـ ${role.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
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
            SizedBox(height: 58, child: ListView(
              key: const ValueKey('guest-section-navigation'),
              scrollDirection: Axis.horizontal,
              children: [
              for (var i = 0; i < role.sections.length; i++)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(
                  key: ValueKey('guest-section-chip-${role.sections[i]}'),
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
      if (!section.contains('دوراتي') && !section.contains('التقدم') &&
          !section.contains('التعلم') &&
          (section.contains('درس') || section.contains('محتوى') || section.contains('دورة') ||
              section.contains('دورات') || section.contains('أكاديميات') ||
              section.contains('برامج') || section.contains('كتالوج') || section.contains('التدريب') ||
              section.contains('قنوات') || section.contains('الاختبارات')))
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
          section.contains('مدرس') || section.contains('كوادر') || section.contains('مستخدمون'))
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
      if (_sectionIndex > 0 && !section.contains('دورة') && !section.contains('دورات') &&
          !section.contains('أكاديميات') && !section.contains('درس') && !section.contains('طلاب') && !section.contains('مدرس') && !section.contains('دفع') &&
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
      _DemoQuiz(key: ValueKey(lesson.title)),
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

  Widget _genericRecords(String title) {
    const sectionRecords = <String, List<(String, String)>>{
      'الأكاديميات': [
        ('أكاديمية الشام', 'سوريا · برامج تقنية ولغات · نشطة'),
        ('أكاديمية المستقبل', 'تعليم عن بعد · قيد التوسع'),
        ('أكاديمية المهارات المهنية', 'تدريب مهني · 14 برنامجاً'),
      ],
      'الدورات': [
        ('أساسيات الحاسوب', '12 درساً · مبتدئ · 65% إنجاز'),
        ('Microsoft Word', '10 دروس · مبتدئ · 35% إنجاز'),
        ('Excel وتحليل البيانات', '16 درساً · متوسط · 20% إنجاز'),
        ('مبادئ البرمجة بلغة Python', '14 درساً · مبتدئ'),
      ],
      'الإعدادات': [
        ('إعدادات المنصة', 'اللغة والمنطقة الزمنية · نموذج'),
        ('سياسات التسجيل', 'تسجيل مباشر أو بموافقة الإدارة'),
        ('إعدادات الإشعارات', 'البريد والتنبيهات داخل المنصة'),
        ('الأمان والصلاحيات', 'إدارة الأدوار ومستويات الوصول'),
      ],
      'الشهادات': [
        ('شهادة أساسيات الحاسوب', 'مؤهل تجريبي · بعد اجتياز التقييم'),
        ('شهادة اللغة الإنجليزية A1', 'قيد استكمال متطلبات البرنامج'),
        ('سجل الشهادات', 'شهادات افتراضية قابلة للتحقق'),
      ],
      'الشهادات الصادرة': [
        ('MYA-DEMO-001', 'أساسيات الحاسوب · صادرة تجريبياً'),
        ('MYA-DEMO-002', 'مهارات Excel · صادرة تجريبياً'),
      ],
      'طلبات الإصدار': [
        ('طلب شهادة سارة أحمد', 'مستوفٍ · بانتظار الاعتماد'),
        ('طلب شهادة محمد خالد', 'ناقص · لم يكتمل التقييم'),
      ],
      'قوالب الشهادات': [
        ('قالب إتمام دورة', 'قالب عربي · نموذج أولي'),
        ('قالب برنامج مهني', 'عربي وإنجليزي · نموذج أولي'),
      ],
      'سجل الإصدارات': [
        ('إصدار شهادة تجريبية', '15 ديسمبر · سجل توضيحي'),
        ('إعادة إصدار شهادة', 'طلب مراجعة · سجل توضيحي'),
      ],
      'الرسائل': [
        ('رسالة من الطالب محمد', 'استفسار عن موعد الحصة'),
        ('رسالة من ولي الأمر', 'طلب متابعة مستوى الابن'),
        ('إشعار من إدارة الأكاديمية', 'تحديث موعد البرنامج'),
      ],
      'طلباتي ومدفوعاتي': [
        ('طلب دورة Excel', '25.00 USD · بانتظار تأكيد الدفع'),
        ('اشتراك اللغة الإنجليزية', '120.00 USD · مدفوع تجريبياً'),
        ('طلب إصدار شهادة', 'مجاني · قيد المراجعة'),
      ],
      'المستخدمون والأدوار': [
        ('مدير الأكاديمية', 'صلاحية إدارة الأكاديمية'),
        ('مشرف المحتوى', 'صلاحية مراجعة النشر'),
        ('مدرّس', 'صلاحية إدارة الدروس والطلاب'),
      ],
      'لوحة الشراكة': [
        ('البرامج المدعومة', 'برنامجان تجريبيان'),
        ('المستفيدون', '200 مستفيد · رقم توضيحي'),
        ('تقارير الأثر', 'مؤشرات افتراضية للعرض'),
      ],
      'الميزانيات التوضيحية': [
        ('ميزانية المهارات الرقمية', '10,000 USD · قيمة افتراضية'),
        ('ميزانية اللغة الإنجليزية', '7,500 USD · قيمة افتراضية'),
      ],
      'المستفيدون': [
        ('مجموعة المستفيدين A', '85 متعلماً · بيانات افتراضية'),
        ('مجموعة المستفيدين B', '115 متعلماً · بيانات افتراضية'),
      ],
      'الزيارات والتقييم': [
        ('زيارة صفية للمدرّس أحمد', 'مجدولة · نموذج إشراف'),
        ('تقييم درس Excel', 'مكتمل · نتيجة توضيحية'),
      ],
      'التدريب والتطوير': [
        ('تدريب استراتيجيات التعليم', 'برنامج داخلي · 6 ساعات'),
        ('ورشة إدارة الصف الرقمي', 'ورشة افتراضية · قيد التسجيل'),
      ],
      'تقارير الكادر': [
        ('تقرير توزيع المدرسين', 'بيانات توضيحية حسب التخصص'),
        ('تقرير التطوير المهني', 'ساعات تدريب افتراضية'),
      ],
      'المراجعة والموافقة': [
        ('مراجعة طلب انضمام', 'بانتظار قرار الإدارة'),
        ('مراجعة محتوى دورة', 'قيد التدقيق الأكاديمي'),
      ],
      'طلبات الانضمام': [
        ('طلب انضمام أكاديمية الشام', 'مقدم · بانتظار تدقيق الوثائق'),
        ('طلب انضمام معهد المستقبل', 'مكتمل · جاهز للمراجعة'),
        ('طلب انضمام مدرّس مستقل', 'ناقص · مطلوب إثبات الهوية'),
      ],
      'الاشتراكات والعمولات': [
        ('الخطة الأساسية', 'اشتراك شهري · 12 أكاديمية'),
        ('عمولة الدورات', 'نسبة توضيحية · 10%'),
        ('تسوية شهر ديسمبر', 'قيد المراجعة المالية'),
      ],
      'العروض والأسعار': [
        ('عرض التسجيل المبكر', 'خصم توضيحي · 15%'),
        ('باقة البرامج المهنية', 'سعر موحد · قابل للتعديل'),
        ('قسيمة الطالب الجديد', 'مفعلة · استخدام تجريبي'),
      ],
      'الواجبات': [
        ('واجب الوحدة الأولى', 'أساسيات الحاسوب · موعد افتراضي'),
        ('تطبيق Excel عملي', 'Excel وتحليل البيانات · قيد التسليم'),
        ('تمرين Python', 'مبادئ البرمجة · لم يبدأ'),
      ],
      'الاختبارات والنتائج': [
        ('اختبار أساسيات الحاسوب', '20 سؤالاً · نتيجة تجريبية'),
        ('تقييم Excel', '15 سؤالاً · قيد التصحيح'),
        ('اختبار Python التمهيدي', '10 أسئلة · مسودة'),
      ],
      'الحصص والمواعيد': [
        ('حصة رياضيات فردية', 'الأحد · 10:00 صباحاً · افتراضي'),
        ('جلسة متابعة الطالب', 'الثلاثاء · 04:00 مساءً · افتراضي'),
        ('موعد تجريبي متاح', 'الخميس · 01:00 ظهراً'),
      ],
      'القنوات والقوائم': [
        ('قناة أكاديميات التقنية', 'قناة مرتبطة تجريبية'),
        ('قائمة دروس البرمجة', '8 مقاطع تعليمية افتراضية'),
        ('قائمة مهارات Excel', '5 مقاطع تعليمية افتراضية'),
      ],
      'التواصل مع المدرسين': [
        ('رسالة إلى المدرّس أحمد', 'استفسار حول الواجب · تجريبي'),
        ('طلب اجتماع مع المرشدة', 'بانتظار الرد · تجريبي'),
        ('إشعار متابعة ولي الأمر', 'تمت المشاهدة · تجريبي'),
      ],
      'جودة التعليم': [
        ('مراجعة خطة مقرر الحاسوب', 'مكتملة · نتيجة توضيحية'),
        ('تقييم درس Excel', 'يحتاج إلى تحسين'),
        ('زيارة صفية افتراضية', 'مجدولة للمراجعة'),
      ],
      'طلبات التسجيل': [
        ('طلب تسجيل سارة أحمد', 'مكتمل · بانتظار القبول'),
        ('طلب تسجيل محمد خالد', 'يحتاج وثيقة إضافية'),
        ('طلب تسجيل ليان عمر', 'قيد التدقيق'),
      ],
      'الشعب والمجموعات': [
        ('مجموعة الحاسوب A', '18 طالباً · نشطة'),
        ('مجموعة اللغة الإنجليزية B', '14 طالباً · نشطة'),
        ('مجموعة Python المسائية', '9 طلاب · تسجيل مفتوح'),
      ],
      'التحويلات': [
        ('تحويل بين شعبتين', 'طلب قيد المراجعة'),
        ('نقل ملف طالب', 'مكتمل · سجل تجريبي'),
      ],
      'الوثائق': [
        ('إثبات هوية الطالب', 'مرفوع · بانتظار التحقق'),
        ('الشهادة السابقة', 'مقبولة · سجل افتراضي'),
        ('موافقة ولي الأمر', 'مطلوبة لاستكمال التسجيل'),
      ],
      'الفواتير': [
        ('فاتورة دورة Excel', '25.00 USD · غير مدفوعة'),
        ('فاتورة اشتراك الأكاديمية', '120.00 USD · مدفوعة'),
        ('إيصال تسجيل الطالب', '15.00 USD · تجريبي'),
      ],
      'طلبات السحب': [
        ('طلب سحب صانع محتوى', '45.00 USD · قيد المراجعة'),
        ('مستحقات المدرّس', '80.00 USD · بانتظار التسوية'),
      ],
      'البلاغات': [
        ('بلاغ عن محتوى دورة', 'قيد المراجعة'),
        ('بلاغ عن تعليق', 'تمت الإحالة للمشرف'),
        ('بلاغ حقوق نشر', 'بانتظار المستندات'),
      ],
      'تذاكر الدعم': [
        ('مشكلة تسجيل الدخول', 'أولوية متوسطة · مفتوحة'),
        ('استفسار عن الدفع', 'أولوية عادية · قيد المعالجة'),
        ('طلب تحديث الملف الشخصي', 'تم الحل · تجريبي'),
      ],
      'الأسئلة الشائعة': [
        ('كيف أسجل في دورة؟', 'إرشادات التسجيل والقبول'),
        ('كيف أحصل على شهادة؟', 'شروط إكمال البرنامج'),
        ('كيف أتواصل مع الدعم؟', 'قنوات المساعدة'),
      ],
      'بنك الأسئلة': [
        ('أسئلة أساسيات الحاسوب', '45 سؤالاً · اختيار متعدد'),
        ('أسئلة Excel', '30 سؤالاً · تطبيق عملي'),
        ('أسئلة Python', '25 سؤالاً · برمجة'),
      ],
      'اعتراضات التقييم': [
        ('اعتراض على نتيجة اختبار', 'بانتظار مراجعة المشرف'),
        ('طلب إعادة تصحيح', 'قيد التدقيق'),
      ],
      'ملفات الموظفين': [
        ('ملف المدرّس أحمد يوسف', 'نشط · بيانات افتراضية'),
        ('ملف المدربة سارة علي', 'نشط · بيانات افتراضية'),
      ],
      'العقود والتكليفات': [
        ('تكليف تدريس أساسيات الحاسوب', 'ساري · نموذج توضيحي'),
        ('عقد مدرب مستقل', 'مسودة · غير ملزم'),
      ],
      'التحقق من الشهادات': [
        ('شهادة MYA-DEMO-001', 'صالحة · سجل توضيحي'),
        ('شهادة MYA-DEMO-002', 'صالحة · سجل توضيحي'),
      ],
      'البرامج المدعومة': [
        ('برنامج المهارات الرقمية', '120 مستفيداً · مؤشر افتراضي'),
        ('برنامج اللغة الإنجليزية', '80 مستفيداً · مؤشر افتراضي'),
      ],
      'الاتفاقيات': [
        ('اتفاقية تعاون تعليمية', 'مسودة للمراجعة'),
        ('مذكرة تفاهم تدريبية', 'سارية · نموذج توضيحي'),
      ],
    };
    final records = sectionRecords[title] ??
        const [
          ('إعدادات عامة', 'خيارات هذا القسم في وضع المعاينة'),
          ('إدارة الطلبات', 'سجلات افتراضية قابلة للاستعراض'),
          ('المراجعة والموافقة', 'عناصر توضيحية لسير العمل'),
          ('الأرشيف والسجل', 'سجل نشاط تجريبي'),
        ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('عناصر $title التجريبية', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      for (final item in records)
        Card(child: ListTile(
          leading: const Icon(Icons.folder_open_outlined),
          title: Text(item.$1),
          subtitle: Text(item.$2),
          trailing: const Icon(Icons.chevron_left),
          onTap: () => _showDemoDetails(item.$1, item.$2),
        )),
    ]);
  }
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
        content: Text('تم تجهيز طلب ${_nameController.text.trim()} محلياً للمعاينة. لم تُرسل أي بيانات إلى الخادم.'),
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
  const _DemoQuiz({super.key});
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
