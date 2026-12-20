import 'package:flutter/material.dart';

void main() => runApp(const MyAcademyPreviewApp());

class MyAcademyPreviewApp extends StatelessWidget {
  const MyAcademyPreviewApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MY ACADEMY — معاينة',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3157A4)),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        cardTheme: const CardThemeData(elevation: 0, margin: EdgeInsets.zero),
      ),
      home: const PreviewShell(),
    );
  }
}

class PreviewShell extends StatefulWidget {
  const PreviewShell({super.key});
  @override
  State<PreviewShell> createState() => _PreviewShellState();
}

class _PreviewShellState extends State<PreviewShell> {
  int selected = 0;
  String query = '';
  final roles = const [
    ('نظرة عامة', Icons.dashboard_outlined),
    ('واجهة الطالب', Icons.school_outlined),
    ('واجهة المدرّس', Icons.co_present_outlined),
    ('واجهة المؤسسة', Icons.apartment_outlined),
    ('الإدارة العامة', Icons.admin_panel_settings_outlined),
    ('صانع المحتوى', Icons.video_library_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 900;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Row(children: [
            CircleAvatar(backgroundColor: Color(0xFF14213D), child: Icon(Icons.school, color: Colors.white)),
            SizedBox(width: 10),
            Text('MY ACADEMY', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: .4)),
          ]),
          actions: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Chip(avatar: Icon(Icons.visibility_outlined, size: 17), label: Text('نسخة معاينة')),
            ),
          ],
        ),
        drawer: wide ? null : Drawer(child: SafeArea(child: _navigation())),
        body: Row(children: [
          if (wide) SizedBox(width: 260, child: _navigation()),
          Expanded(child: Column(children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF14213D), Color(0xFF3157A4)]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('استكشف MY ACADEMY', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                SizedBox(height: 6),
                Text('معاينة تفاعلية لواجهات الطالب والمدرّس والمؤسسة والإدارة وصانع المحتوى.', style: TextStyle(color: Colors.white70)),
                SizedBox(height: 10),
                Text('بيانات توضيحية افتراضية — لا يوجد اتصال بحسابات أو مدفوعات حقيقية.', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ]),
            ),
            Expanded(child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _page(selected),
            )),
          ])),
        ]),
      ),
    );
  }

  Widget _navigation() => Container(
    color: Colors.white,
    child: ListView(padding: const EdgeInsets.all(14), children: [
      const Padding(padding: EdgeInsets.all(12), child: Text('مساحات المنصة', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF64748B)))),
      for (var i = 0; i < roles.length; i++)
        ListTile(
          selected: selected == i,
          selectedColor: const Color(0xFF244B91),
          selectedTileColor: const Color(0xFFEAF0FC),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Icon(roles[i].$2),
          title: Text(roles[i].$1),
          onTap: () => setState(() => selected = i),
        ),
      const Divider(height: 28),
      const ListTile(leading: Icon(Icons.person_outline), title: Text('المطوّر: ابراهيم زينب')),
      const ListTile(leading: Icon(Icons.info_outline), title: Text('إصدار تعريفي تجريبي')),
    ]),
  );

  Widget _page(int index) {
    switch (index) {
      case 1:
        return _workspace('مساحة الطالب', 'تابع تعلّمك واشتراكاتك وإنجازاتك من مكان واحد.', Icons.school_outlined,
          [('الدورات المسجل بها', '4', Icons.menu_book), ('نسبة التقدم', '68%', Icons.trending_up), ('الشهادات', '2', Icons.workspace_premium), ('الطلبات', '1', Icons.receipt_long)],
          [('أساسيات الذكاء الاصطناعي', 'تقدمك 82% · آخر نشاط اليوم'), ('Excel للمحاسبة', 'تقدمك 64% · 8 وحدات'), ('اللغة الإنجليزية — المستوى A2', 'تقدمك 47% · 12 درساً')],
          ['متابعة التعلم', 'استعراض الشهادات', 'سجل الطلبات']);
      case 2:
        return _workspace('مساحة المدرّس', 'إدارة الدورات والطلاب والواجبات والتقييمات.', Icons.co_present_outlined,
          [('دوراتي', '6', Icons.menu_book), ('الطلاب', '248', Icons.groups), ('واجبات للتصحيح', '13', Icons.assignment), ('متوسط التقييم', '4.8', Icons.star)],
          [('مقدمة في البرمجة', '86 طالباً · نشطة'), ('تحليل البيانات باستخدام Excel', '54 طالباً · نشطة'), ('مهارات العرض والتقديم', '32 طالباً · مسودة')],
          ['إدارة الدورات', 'متابعة الطلاب', 'التقييمات والواجبات']);
      case 3:
        return _workspace('مساحة المؤسسة', 'لوحة موحدة للأكاديميات والمدربين والتسجيلات والإيرادات.', Icons.apartment_outlined,
          [('الأكاديميات', '3', Icons.account_balance), ('المدرّبون', '18', Icons.groups), ('التسجيلات', '426', Icons.how_to_reg), ('الإيراد التوضيحي', '12,450\, Icons.payments)],
          [('أكاديمية التقنية', '12 دورة · 184 متعلماً'), ('أكاديمية اللغات', '8 دورات · 151 متعلماً'), ('أكاديمية الإدارة', '5 دورات · 91 متعلماً')],
          ['إدارة الأكاديميات', 'إدارة المدرّبين', 'التسجيلات والتقارير']);
      case 4:
        return _workspace('لوحة الإدارة العامة', 'متابعة المنصة والأكاديميات والموافقات والمدفوعات.', Icons.admin_panel_settings_outlined,
          [('المستخدمون', '8,420', Icons.people), ('الأكاديميات', '36', Icons.apartment), ('طلبات المراجعة', '17', Icons.fact_check), ('المدفوعات المعلقة', '9', Icons.pending_actions)],
          [('مراجعة أكاديمية جديدة', 'طلب تجريبي · قيد المراجعة'), ('اعتماد دورة للنشر', 'طلب تجريبي · يحتاج تدقيقاً'), ('مطابقة دفعة', 'عملية افتراضية · معلّقة')],
          ['إدارة المستخدمين والأدوار', 'مراجعة الأكاديميات والدورات', 'المدفوعات والعمولات']);
      case 5:
        return _workspace('مساحة صانع المحتوى', 'إدارة المحتوى والقنوات والأرباح وطلبات السحب.', Icons.video_library_outlined,
          [('المحتويات', '14', Icons.video_library), ('المشاهدات', '32.8K', Icons.visibility), ('التقييم', '4.9', Icons.star), ('أرباح تقديرية', '1,280\, Icons.account_balance_wallet)],
          [('سلسلة تعلم البرمجة', '8 فيديوهات · منشورة'), ('مهارات العمل الحر', '4 وحدات · مسودة'), ('اختبارات Excel', '2 اختبار · منشور')],
          ['مكتبة المحتوى', 'إحصاءات المشاهدة', 'الأرباح وطلبات السحب']);
      default:
        return _overview();
    }
  }

  Widget _overview() => ListView(
    key: const ValueKey('overview'),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      const Text('منصة تعليمية متكاملة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('اختر مساحة من القائمة للتعرف على الشاشات والوظائف الرئيسية.'),
      const SizedBox(height: 18),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 1; i < roles.length; i++)
          SizedBox(width: 260, child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => selected = i),
            child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(child: Icon(roles[i].$2)),
              const SizedBox(height: 12),
              Text(roles[i].$1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 5),
              Text(_roleDescription(i), style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 12),
              const Row(children: [Text('فتح المعاينة'), Spacer(), Icon(Icons.arrow_back)]),
            ])),
          ))),
      ]),
      const SizedBox(height: 18),
      const Text('رحلة المتعلم', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      const Wrap(spacing: 8, runSpacing: 8, children: [
        _StepChip('1', 'استكشاف الأكاديميات'), _StepChip('2', 'اختيار الدورة'),
        _StepChip('3', 'التسجيل والشراء'), _StepChip('4', 'التعلم والتقييم'),
        _StepChip('5', 'الشهادة والإنجاز'),
      ]),
    ],
  );

  String _roleDescription(int i) => const [
    '', 'الدورات والتقدم والشهادات والطلبات.', 'الدورات والطلاب والواجبات والتقييمات.',
    'الأكاديميات والمدربون والتسجيلات والتقارير.', 'المستخدمون والموافقات والمدفوعات والحوكمة.',
    'المحتوى والمشاهدات والأرباح وطلبات السحب.',
  ][i];

  Widget _workspace(String title, String subtitle, IconData icon, List<(String,String,IconData)> stats, List<(String,String)> rows, List<String> actions) => ListView(
    key: ValueKey(title),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      Row(children: [CircleAvatar(radius: 25, child: Icon(icon, size: 27)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.black54))]))]),
      const SizedBox(height: 18),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final s in stats) SizedBox(width: 180, child: _StatCard(s.$1, s.$2, s.$3))]),
      const SizedBox(height: 22),
      Text(indexSectionTitle(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      for (final row in rows) Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.insert_chart_outlined)), title: Text(row.$1), subtitle: Text(row.$2), trailing: const Icon(Icons.chevron_left))),
      const SizedBox(height: 20),
      const Text('اختصارات المساحة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final a in actions) OutlinedButton.icon(onPressed: () => _showDemoNotice(a), icon: const Icon(Icons.open_in_new), label: Text(a))]),
      const SizedBox(height: 18),
      const _DemoNotice(),
    ],
  );

  String indexSectionTitle(String title) => title == 'لوحة الإدارة العامة' ? 'قائمة المراجعات والتنبيهات' : 'العناصر الأخيرة';

  void _showDemoNotice(String action) => showDialog<void>(context: context, builder: (_) => AlertDialog(
    title: Text(action),
    content: const Text('هذه شاشة تعريفية ببيانات افتراضية. العمليات الفعلية غير مفعّلة في نسخة المعاينة.'),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
  ));
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.icon);
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: const Color(0xFF3157A4)), const SizedBox(height: 12),
    Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: Colors.black54)),
  ])));
}

class _StepChip extends StatelessWidget {
  const _StepChip(this.number, this.label);
  final String number, label;
  @override
  Widget build(BuildContext context) => Chip(avatar: CircleAvatar(child: Text(number)), label: Text(label));
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(14), child: Row(children: [
    Icon(Icons.info_outline), SizedBox(width: 10), Expanded(child: Text('نسخة المعاينة: جميع الأرقام والأسماء تجريبية، ولا يتم حفظ أي تعديل أو تنفيذ دفع حقيقي.')),
  ])));
}
, Icons.payments)],
          [('أكاديمية التقنية', '12 دورة · 184 متعلماً'), ('أكاديمية اللغات', '8 دورات · 151 متعلماً'), ('أكاديمية الإدارة', '5 دورات · 91 متعلماً')],
          ['إدارة الأكاديميات', 'إدارة المدرّبين', 'التسجيلات والتقارير']);
      case 4:
        return _workspace('لوحة الإدارة العامة', 'متابعة المنصة والأكاديميات والموافقات والمدفوعات.', Icons.admin_panel_settings_outlined,
          [('المستخدمون', '8,420', Icons.people), ('الأكاديميات', '36', Icons.apartment), ('طلبات المراجعة', '17', Icons.fact_check), ('المدفوعات المعلقة', '9', Icons.pending_actions)],
          [('مراجعة أكاديمية جديدة', 'طلب تجريبي · قيد المراجعة'), ('اعتماد دورة للنشر', 'طلب تجريبي · يحتاج تدقيقاً'), ('مطابقة دفعة', 'عملية افتراضية · معلّقة')],
          ['إدارة المستخدمين والأدوار', 'مراجعة الأكاديميات والدورات', 'المدفوعات والعمولات']);
      case 5:
        return _workspace('مساحة صانع المحتوى', 'إدارة المحتوى والقنوات والأرباح وطلبات السحب.', Icons.video_library_outlined,
          [('المحتويات', '14', Icons.video_library), ('المشاهدات', '32.8K', Icons.visibility), ('التقييم', '4.9', Icons.star), ('أرباح تقديرية', '1,280$', Icons.account_balance_wallet)],
          [('سلسلة تعلم البرمجة', '8 فيديوهات · منشورة'), ('مهارات العمل الحر', '4 وحدات · مسودة'), ('اختبارات Excel', '2 اختبار · منشور')],
          ['مكتبة المحتوى', 'إحصاءات المشاهدة', 'الأرباح وطلبات السحب']);
      default:
        return _overview();
    }
  }

  Widget _overview() => ListView(
    key: const ValueKey('overview'),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      const Text('منصة تعليمية متكاملة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('اختر مساحة من القائمة للتعرف على الشاشات والوظائف الرئيسية.'),
      const SizedBox(height: 18),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 1; i < roles.length; i++)
          SizedBox(width: 260, child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => selected = i),
            child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(child: Icon(roles[i].$2)),
              const SizedBox(height: 12),
              Text(roles[i].$1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 5),
              Text(_roleDescription(i), style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 12),
              const Row(children: [Text('فتح المعاينة'), Spacer(), Icon(Icons.arrow_back)]),
            ])),
          ))),
      ]),
      const SizedBox(height: 18),
      const Text('رحلة المتعلم', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      const Wrap(spacing: 8, runSpacing: 8, children: [
        _StepChip('1', 'استكشاف الأكاديميات'), _StepChip('2', 'اختيار الدورة'),
        _StepChip('3', 'التسجيل والشراء'), _StepChip('4', 'التعلم والتقييم'),
        _StepChip('5', 'الشهادة والإنجاز'),
      ]),
    ],
  );

  String _roleDescription(int i) => const [
    '', 'الدورات والتقدم والشهادات والطلبات.', 'الدورات والطلاب والواجبات والتقييمات.',
    'الأكاديميات والمدربون والتسجيلات والتقارير.', 'المستخدمون والموافقات والمدفوعات والحوكمة.',
    'المحتوى والمشاهدات والأرباح وطلبات السحب.',
  ][i];

  Widget _workspace(String title, String subtitle, IconData icon, List<(String,String,IconData)> stats, List<(String,String)> rows, List<String> actions) => ListView(
    key: ValueKey(title),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      Row(children: [CircleAvatar(radius: 25, child: Icon(icon, size: 27)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.black54))]))]),
      const SizedBox(height: 18),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final s in stats) SizedBox(width: 180, child: _StatCard(s.$1, s.$2, s.$3))]),
      const SizedBox(height: 22),
      Text(indexSectionTitle(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      for (final row in rows) Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.insert_chart_outlined)), title: Text(row.$1), subtitle: Text(row.$2), trailing: const Icon(Icons.chevron_left))),
      const SizedBox(height: 20),
      const Text('اختصارات المساحة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final a in actions) OutlinedButton.icon(onPressed: () => _showDemoNotice(a), icon: const Icon(Icons.open_in_new), label: Text(a))]),
      const SizedBox(height: 18),
      const _DemoNotice(),
    ],
  );

  String indexSectionTitle(String title) => title == 'لوحة الإدارة العامة' ? 'قائمة المراجعات والتنبيهات' : 'العناصر الأخيرة';

  void _showDemoNotice(String action) => showDialog<void>(context: context, builder: (_) => AlertDialog(
    title: Text(action),
    content: const Text('هذه شاشة تعريفية ببيانات افتراضية. العمليات الفعلية غير مفعّلة في نسخة المعاينة.'),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
  ));
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.icon);
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: const Color(0xFF3157A4)), const SizedBox(height: 12),
    Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: Colors.black54)),
  ])));
}

class _StepChip extends StatelessWidget {
  const _StepChip(this.number, this.label);
  final String number, label;
  @override
  Widget build(BuildContext context) => Chip(avatar: CircleAvatar(child: Text(number)), label: Text(label));
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(14), child: Row(children: [
    Icon(Icons.info_outline), SizedBox(width: 10), Expanded(child: Text('نسخة المعاينة: جميع الأرقام والأسماء تجريبية، ولا يتم حفظ أي تعديل أو تنفيذ دفع حقيقي.')),
  ])));
}
, Icons.account_balance_wallet)],
          [('سلسلة تعلم البرمجة', '8 فيديوهات · منشورة'), ('مهارات العمل الحر', '4 وحدات · مسودة'), ('اختبارات Excel', '2 اختبار · منشور')],
          ['مكتبة المحتوى', 'إحصاءات المشاهدة', 'الأرباح وطلبات السحب']);
      default:
        return _overview();
    }
  }

  Widget _overview() => ListView(
    key: const ValueKey('overview'),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      const Text('منصة تعليمية متكاملة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('اختر مساحة من القائمة للتعرف على الشاشات والوظائف الرئيسية.'),
      const SizedBox(height: 18),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 1; i < roles.length; i++)
          SizedBox(width: 260, child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => selected = i),
            child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(child: Icon(roles[i].$2)),
              const SizedBox(height: 12),
              Text(roles[i].$1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 5),
              Text(_roleDescription(i), style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 12),
              const Row(children: [Text('فتح المعاينة'), Spacer(), Icon(Icons.arrow_back)]),
            ])),
          ))),
      ]),
      const SizedBox(height: 18),
      const Text('رحلة المتعلم', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      const Wrap(spacing: 8, runSpacing: 8, children: [
        _StepChip('1', 'استكشاف الأكاديميات'), _StepChip('2', 'اختيار الدورة'),
        _StepChip('3', 'التسجيل والشراء'), _StepChip('4', 'التعلم والتقييم'),
        _StepChip('5', 'الشهادة والإنجاز'),
      ]),
    ],
  );

  String _roleDescription(int i) => const [
    '', 'الدورات والتقدم والشهادات والطلبات.', 'الدورات والطلاب والواجبات والتقييمات.',
    'الأكاديميات والمدربون والتسجيلات والتقارير.', 'المستخدمون والموافقات والمدفوعات والحوكمة.',
    'المحتوى والمشاهدات والأرباح وطلبات السحب.',
  ][i];

  Widget _workspace(String title, String subtitle, IconData icon, List<(String,String,IconData)> stats, List<(String,String)> rows, List<String> actions) => ListView(
    key: ValueKey(title),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      Row(children: [CircleAvatar(radius: 25, child: Icon(icon, size: 27)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.black54))]))]),
      const SizedBox(height: 18),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final s in stats) SizedBox(width: 180, child: _StatCard(s.$1, s.$2, s.$3))]),
      const SizedBox(height: 22),
      Text(indexSectionTitle(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      for (final row in rows) Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.insert_chart_outlined)), title: Text(row.$1), subtitle: Text(row.$2), trailing: const Icon(Icons.chevron_left))),
      const SizedBox(height: 20),
      const Text('اختصارات المساحة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final a in actions) OutlinedButton.icon(onPressed: () => _showDemoNotice(a), icon: const Icon(Icons.open_in_new), label: Text(a))]),
      const SizedBox(height: 18),
      const _DemoNotice(),
    ],
  );

  String indexSectionTitle(String title) => title == 'لوحة الإدارة العامة' ? 'قائمة المراجعات والتنبيهات' : 'العناصر الأخيرة';

  void _showDemoNotice(String action) => showDialog<void>(context: context, builder: (_) => AlertDialog(
    title: Text(action),
    content: const Text('هذه شاشة تعريفية ببيانات افتراضية. العمليات الفعلية غير مفعّلة في نسخة المعاينة.'),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
  ));
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.icon);
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: const Color(0xFF3157A4)), const SizedBox(height: 12),
    Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: Colors.black54)),
  ])));
}

class _StepChip extends StatelessWidget {
  const _StepChip(this.number, this.label);
  final String number, label;
  @override
  Widget build(BuildContext context) => Chip(avatar: CircleAvatar(child: Text(number)), label: Text(label));
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(14), child: Row(children: [
    Icon(Icons.info_outline), SizedBox(width: 10), Expanded(child: Text('نسخة المعاينة: جميع الأرقام والأسماء تجريبية، ولا يتم حفظ أي تعديل أو تنفيذ دفع حقيقي.')),
  ])));
}
, Icons.payments)],
          [('أكاديمية التقنية', '12 دورة · 184 متعلماً'), ('أكاديمية اللغات', '8 دورات · 151 متعلماً'), ('أكاديمية الإدارة', '5 دورات · 91 متعلماً')],
          ['إدارة الأكاديميات', 'إدارة المدرّبين', 'التسجيلات والتقارير']);
      case 4:
        return _workspace('لوحة الإدارة العامة', 'متابعة المنصة والأكاديميات والموافقات والمدفوعات.', Icons.admin_panel_settings_outlined,
          [('المستخدمون', '8,420', Icons.people), ('الأكاديميات', '36', Icons.apartment), ('طلبات المراجعة', '17', Icons.fact_check), ('المدفوعات المعلقة', '9', Icons.pending_actions)],
          [('مراجعة أكاديمية جديدة', 'طلب تجريبي · قيد المراجعة'), ('اعتماد دورة للنشر', 'طلب تجريبي · يحتاج تدقيقاً'), ('مطابقة دفعة', 'عملية افتراضية · معلّقة')],
          ['إدارة المستخدمين والأدوار', 'مراجعة الأكاديميات والدورات', 'المدفوعات والعمولات']);
      case 5:
        return _workspace('مساحة صانع المحتوى', 'إدارة المحتوى والقنوات والأرباح وطلبات السحب.', Icons.video_library_outlined,
          [('المحتويات', '14', Icons.video_library), ('المشاهدات', '32.8K', Icons.visibility), ('التقييم', '4.9', Icons.star), ('أرباح تقديرية', '1,280$', Icons.account_balance_wallet)],
          [('سلسلة تعلم البرمجة', '8 فيديوهات · منشورة'), ('مهارات العمل الحر', '4 وحدات · مسودة'), ('اختبارات Excel', '2 اختبار · منشور')],
          ['مكتبة المحتوى', 'إحصاءات المشاهدة', 'الأرباح وطلبات السحب']);
      default:
        return _overview();
    }
  }

  Widget _overview() => ListView(
    key: const ValueKey('overview'),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      const Text('منصة تعليمية متكاملة', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      const Text('اختر مساحة من القائمة للتعرف على الشاشات والوظائف الرئيسية.'),
      const SizedBox(height: 18),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (var i = 1; i < roles.length; i++)
          SizedBox(width: 260, child: Card(child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => selected = i),
            child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(child: Icon(roles[i].$2)),
              const SizedBox(height: 12),
              Text(roles[i].$1, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              const SizedBox(height: 5),
              Text(_roleDescription(i), style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 12),
              const Row(children: [Text('فتح المعاينة'), Spacer(), Icon(Icons.arrow_back)]),
            ])),
          ))),
      ]),
      const SizedBox(height: 18),
      const Text('رحلة المتعلم', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      const Wrap(spacing: 8, runSpacing: 8, children: [
        _StepChip('1', 'استكشاف الأكاديميات'), _StepChip('2', 'اختيار الدورة'),
        _StepChip('3', 'التسجيل والشراء'), _StepChip('4', 'التعلم والتقييم'),
        _StepChip('5', 'الشهادة والإنجاز'),
      ]),
    ],
  );

  String _roleDescription(int i) => const [
    '', 'الدورات والتقدم والشهادات والطلبات.', 'الدورات والطلاب والواجبات والتقييمات.',
    'الأكاديميات والمدربون والتسجيلات والتقارير.', 'المستخدمون والموافقات والمدفوعات والحوكمة.',
    'المحتوى والمشاهدات والأرباح وطلبات السحب.',
  ][i];

  Widget _workspace(String title, String subtitle, IconData icon, List<(String,String,IconData)> stats, List<(String,String)> rows, List<String> actions) => ListView(
    key: ValueKey(title),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
    children: [
      Row(children: [CircleAvatar(radius: 25, child: Icon(icon, size: 27)), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)), Text(subtitle, style: const TextStyle(color: Colors.black54))]))]),
      const SizedBox(height: 18),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final s in stats) SizedBox(width: 180, child: _StatCard(s.$1, s.$2, s.$3))]),
      const SizedBox(height: 22),
      Text(indexSectionTitle(title), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      for (final row in rows) Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.insert_chart_outlined)), title: Text(row.$1), subtitle: Text(row.$2), trailing: const Icon(Icons.chevron_left))),
      const SizedBox(height: 20),
      const Text('اختصارات المساحة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final a in actions) OutlinedButton.icon(onPressed: () => _showDemoNotice(a), icon: const Icon(Icons.open_in_new), label: Text(a))]),
      const SizedBox(height: 18),
      const _DemoNotice(),
    ],
  );

  String indexSectionTitle(String title) => title == 'لوحة الإدارة العامة' ? 'قائمة المراجعات والتنبيهات' : 'العناصر الأخيرة';

  void _showDemoNotice(String action) => showDialog<void>(context: context, builder: (_) => AlertDialog(
    title: Text(action),
    content: const Text('هذه شاشة تعريفية ببيانات افتراضية. العمليات الفعلية غير مفعّلة في نسخة المعاينة.'),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
  ));
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.icon);
  final String label, value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: const Color(0xFF3157A4)), const SizedBox(height: 12),
    Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
    Text(label, style: const TextStyle(color: Colors.black54)),
  ])));
}

class _StepChip extends StatelessWidget {
  const _StepChip(this.number, this.label);
  final String number, label;
  @override
  Widget build(BuildContext context) => Chip(avatar: CircleAvatar(child: Text(number)), label: Text(label));
}

class _DemoNotice extends StatelessWidget {
  const _DemoNotice();
  @override
  Widget build(BuildContext context) => const Card(child: Padding(padding: EdgeInsets.all(14), child: Row(children: [
    Icon(Icons.info_outline), SizedBox(width: 10), Expanded(child: Text('نسخة المعاينة: جميع الأرقام والأسماء تجريبية، ولا يتم حفظ أي تعديل أو تنفيذ دفع حقيقي.')),
  ])));
}
