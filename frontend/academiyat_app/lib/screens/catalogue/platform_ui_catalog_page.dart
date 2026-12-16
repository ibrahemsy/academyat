import 'package:flutter/material.dart';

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
    _UiModule('السوق والمنشئون', 'مكتبة الوسائط', 'إدارة ملفات الدروس والصور والمرفقات', Icons.perm_media_outlined, ['الملفات', 'التصنيفات', 'مساحة التخزين']),
    _UiModule('السوق والمنشئون', 'طلبات السحب', 'عرض الأرباح وطلبات صرف المستحقات', Icons.account_balance_wallet_outlined, ['الرصيد المتاح', 'المبلغ المطلوب', 'طريقة الاستلام']),
    _UiModule('المالية والمدفوعات', 'المحفظة والرصيد', 'حركة الرصيد والإيداعات والتسويات', Icons.account_balance_outlined, ['الرصيد الحالي', 'آخر الحركات', 'إضافة حركة تجريبية']),
    _UiModule('المالية والمدفوعات', 'الفواتير والإيصالات', 'تفاصيل الفاتورة والطباعة وحالة السداد', Icons.receipt_long_outlined, ['رقم الفاتورة', 'تاريخ الإصدار', 'حالة السداد']),
    _UiModule('المالية والمدفوعات', 'طرق الدفع', 'بطاقة أو رصيد أو دفع يدوي لدى المؤسسة', Icons.payment_outlined, ['بطاقة مصرفية', 'رصيد الحساب', 'دفع لدى المؤسسة']),
    _UiModule('الإدارة والحوكمة', 'الدول والعملات', 'إعداد البلدان والعملات واللغة الافتراضية', Icons.public_outlined, ['الدولة', 'العملة', 'اللغة']),
    _UiModule('الإدارة والحوكمة', 'الأدوار والصلاحيات', 'مراجعة صلاحيات كل دور ونطاق الوصول', Icons.admin_panel_settings_outlined, ['اسم الدور', 'نطاق الصلاحية', 'الوصول إلى الأقسام']),
    _UiModule('الإدارة والحوكمة', 'سجل التدقيق', 'متابعة تغييرات المستخدمين والإجراءات الإدارية', Icons.history_outlined, ['نوع الإجراء', 'المستخدم', 'التاريخ']),
    _UiModule('الإدارة والحوكمة', 'الإشعارات والتنبيهات', 'مركز إشعارات الحساب والمنصة', Icons.notifications_active_outlined, ['إشعارات الحساب', 'إشعارات الدورات', 'إعدادات التنبيه']),
    _UiModule('الدعم والمعلومات', 'مركز المساعدة', 'الأسئلة الشائعة وطلبات الدعم الفني', Icons.help_outline, ['البحث في المساعدة', 'الأسئلة الشائعة', 'فتح تذكرة']),
    _UiModule('الدعم والمعلومات', 'تواصل معنا', 'قنوات التواصل وإرسال رسالة لفريق المنصة', Icons.contact_support_outlined, ['الاسم', 'البريد الإلكتروني', 'موضوع الرسالة']),
    _UiModule('الدعم والمعلومات', 'الشروط والخصوصية', 'عرض السياسات القانونية وإعدادات الخصوصية', Icons.policy_outlined, ['شروط الاستخدام', 'سياسة الخصوصية', 'الموافقة']),
    _UiModule('الدعم والمعلومات', 'إعدادات الحساب', 'اللغة والمظهر والتنبيهات وتفضيلات المستخدم', Icons.tune_outlined, ['لغة الواجهة', 'المظهر', 'التنبيهات']),
    _UiModule('الحسابات والهوية', 'التسجيل وإنشاء الحساب', 'اختيار نوع الحساب وبيانات التسجيل والموافقة على الشروط', Icons.person_add_alt_1_outlined, ['نوع الحساب', 'الاسم الكامل', 'البريد الإلكتروني']),
    _UiModule('الحسابات والهوية', 'الجلسة ومستوى الوصول', 'عرض الجلسات النشطة والأجهزة ومستوى صلاحيات الحساب', Icons.devices_outlined, ['الجهاز الحالي', 'الجلسات النشطة', 'مستوى الوصول']),
    _UiModule('الأكاديميات والمؤسسات', 'طلبات الانضمام للأكاديميات', 'متابعة طلبات الطلاب والمدرسين وحالات الموافقة', Icons.how_to_reg_outlined, ['اسم مقدم الطلب', 'نوع العضوية', 'حالة الطلب']),
    _UiModule('الأكاديميات والمؤسسات', 'الملف العام للأكاديمية والمدرس', 'معاينة صفحات التعريف العامة وبيانات التواصل والتخصصات', Icons.badge_outlined, ['الاسم الظاهر', 'نبذة تعريفية', 'التخصصات']),
    _UiModule('السوق والمنشئون', 'مراجعة الدورات والنشر', 'متابعة حالة مراجعة الدورة ومتطلبات النشر والملاحظات', Icons.fact_check_outlined, ['اسم الدورة', 'حالة المراجعة', 'ملاحظات المراجع']),
    _UiModule('المالية والمدفوعات', 'تقارير الإيرادات والعمولات', 'عرض الإيرادات والعمولات ومستحقات الأكاديميات والمنشئين', Icons.query_stats_outlined, ['الفترة', 'إجمالي الإيرادات', 'العمولات المستحقة']),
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
  late final List<TextEditingController> _controllers;
  bool _saved = false;
  String _recordQuery = '';
  late final List<Map<String, String>> _records;
  @override
  void initState() {
    super.initState();
    _controllers = List.generate(widget.module.fields.length, (_) => TextEditingController());
    _records = List.generate(3, (index) => {
      for (var i = 0; i < widget.module.fields.length; i++)
        widget.module.fields[i]: 'مثال ${index + 1} — ${widget.module.fields[i]}',
    });
  }
  @override
  void dispose() { for (final controller in _controllers) { controller.dispose(); } super.dispose(); }

  TextInputType _keyboardTypeFor(String field) {
    final normalized = field.toLowerCase();
    if (normalized.contains('بريد') || normalized.contains('email')) return TextInputType.emailAddress;
    if (normalized.contains('رابط') || normalized.contains('url') || normalized.contains('link')) return TextInputType.url;
    if (normalized.contains('هاتف') || normalized.contains('جوال') || normalized.contains('phone')) return TextInputType.phone;
    if (normalized.contains('تاريخ') || normalized.contains('date')) return TextInputType.datetime;
    if (normalized.contains('مبلغ') || normalized.contains('عدد') || normalized.contains('نسبة') ||
        normalized.contains('درجة') || normalized.contains('سعر') || normalized.contains('رصيد') ||
        normalized.contains('amount') || normalized.contains('number') || normalized.contains('percent') ||
        normalized.contains('price')) {
      return const TextInputType.numberWithOptions(decimal: true, signed: false);
    }
    return TextInputType.text;
  }

  bool _isSecretField(String field) {
    final normalized = field.toLowerCase();
    return normalized.contains('كلمة المرور') || normalized.contains('password');
  }

  String? _validateField(String field, String? rawValue) {
    final value = rawValue?.trim() ?? '';
    if (value.isEmpty) return 'هذا الحقل مطلوب';
    final normalized = field.toLowerCase();
    if (normalized.contains('بريد') || normalized.contains('email')) {
      final match = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+').firstMatch(value);
      if (match == null || match.end != value.length) return 'أدخل بريداً إلكترونياً صحيحاً';
    }
    if (normalized.contains('رابط') || normalized.contains('url') || normalized.contains('link')) {
      final uri = Uri.tryParse(value);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty ||
          !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
        return 'أدخل رابطاً صحيحاً يبدأ بـ http أو https';
      }
    }
    if (normalized.contains('نسبة') || normalized.contains('percent')) {
      final number = double.tryParse(value.replaceAll(',', '.'));
      if (number == null || number < 0 || number > 100) return 'أدخل نسبة بين 0 و100';
    }
    if (normalized.contains('مبلغ') || normalized.contains('عدد') || normalized.contains('درجة') ||
        normalized.contains('سعر') || normalized.contains('رصيد') || normalized.contains('amount') ||
        normalized.contains('number') || normalized.contains('price')) {
      final number = double.tryParse(value.replaceAll(',', '.'));
      if (number == null || number < 0) return 'أدخل قيمة رقمية صحيحة غير سالبة';
    }
    return null;
  }

  Future<void> _addRecord() async {
    final controllers = List.generate(widget.module.fields.length, (_) => TextEditingController());
    final formKey = GlobalKey<FormState>();
    final record = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إضافة سجل — ${widget.module.title}'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.module.fields.length; i++) ...[
                      TextFormField(
                        controller: controllers[i],
                        keyboardType: _keyboardTypeFor(widget.module.fields[i]),
                        obscureText: _isSecretField(widget.module.fields[i]),
                        textInputAction: i == widget.module.fields.length - 1 ? TextInputAction.done : TextInputAction.next,
                        decoration: InputDecoration(labelText: widget.module.fields[i], border: const OutlineInputBorder()),
                        validator: (value) => _validateField(widget.module.fields[i], value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, {
                  for (var i = 0; i < widget.module.fields.length; i++)
                    widget.module.fields[i]: controllers[i].text.trim(),
                });
              },
              child: const Text('إضافة محلية'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers) { controller.dispose(); }
    if (record != null && mounted) {
      setState(() { _records.insert(0, record); _saved = false; });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضيف السجل إلى بيانات المعاينة المحلية فقط.')),
      );
    }
  }

  Future<void> _editRecord(Map<String, String> existing) async {
    final controllers = [
      for (final field in widget.module.fields)
        TextEditingController(text: existing[field] ?? ''),
    ];
    final formKey = GlobalKey<FormState>();
    final updated = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تعديل سجل — ${widget.module.title}'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.module.fields.length; i++) ...[
                      TextFormField(
                        controller: controllers[i],
                        keyboardType: _keyboardTypeFor(widget.module.fields[i]),
                        obscureText: _isSecretField(widget.module.fields[i]),
                        textInputAction: i == widget.module.fields.length - 1 ? TextInputAction.done : TextInputAction.next,
                        decoration: InputDecoration(labelText: widget.module.fields[i], border: const OutlineInputBorder()),
                        validator: (value) => _validateField(widget.module.fields[i], value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, {
                  for (var i = 0; i < widget.module.fields.length; i++)
                    widget.module.fields[i]: controllers[i].text.trim(),
                });
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers) { controller.dispose(); }
    if (updated != null && mounted) {
      setState(() {
        final index = _records.indexOf(existing);
        if (index >= 0) _records[index] = updated;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تحديث السجل في بيانات المعاينة المحلية فقط.')),
      );
    }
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
            TextFormField(
              controller: _controllers[i],
              keyboardType: _keyboardTypeFor(module.fields[i]),
              obscureText: _isSecretField(module.fields[i]),
              textInputAction: i == module.fields.length - 1 ? TextInputAction.done : TextInputAction.next,
              decoration: InputDecoration(labelText: module.fields[i], border: const OutlineInputBorder()),
              validator: (value) => _validateField(module.fields[i], value),
            ),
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
          const SizedBox(height: 12), Text('أقسام الواجهة', style: Theme.of(context).textTheme.titleMedium),
          for (final field in module.fields) Card(child: ListTile(leading: const Icon(Icons.view_list_outlined), title: Text(field), subtitle: const Text('قسم جاهز للربط في المرحلة التالية.'))),
        ]);
        final filteredRecords = _records.where((record) => record.values.any(
          (value) => value.toLowerCase().contains(_recordQuery.trim().toLowerCase()),
        )).toList();
        final recordsPanel = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('سجلات تجريبية', style: Theme.of(context).textTheme.titleLarge)),
                Text('${_records.length} سجل'),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  key: const ValueKey('module-add-record'),
                  onPressed: _addRecord,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة سجل'),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('module-record-search'),
                onChanged: (value) => setState(() => _recordQuery = value),
                decoration: const InputDecoration(
                  labelText: 'ابحث في السجلات',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              if (filteredRecords.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('لا توجد سجلات مطابقة. جرّب عبارة أخرى أو أضف سجلاً جديداً.'),
                )
              else
                for (final record in filteredRecords)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(record.values.first),
                      subtitle: Text(record.entries.skip(1).map((e) => '${e.key}: ${e.value}').join(' • ')),
                      trailing: Wrap(
                        spacing: 0,
                        children: [
                          IconButton(
                            tooltip: 'تعديل في المعاينة',
                            onPressed: () => _editRecord(record),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'حذف من المعاينة',
                            onPressed: () {
                              setState(() => _records.remove(record));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم الحذف من بيانات المعاينة المحلية فقط.')),
                              );
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 4),
              const Text('هذه السجلات افتراضية ومؤقتة داخل الشاشة؛ لا تُحفظ في الخادم أو قاعدة بيانات.',
                style: TextStyle(color: Colors.grey)),
            ]),
          ),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: overview),
                  const SizedBox(width: 16),
                  Expanded(child: form),
                ])
              : Column(children: [overview, const SizedBox(height: 14), form]),
            const SizedBox(height: 16),
            recordsPanel,
          ]),
        );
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
).hasMatch(value)) return 'أدخل بريداً إلكترونياً صحيحاً';
    }
    if (normalized.contains('رابط') || normalized.contains('url') || normalized.contains('link')) {
      final uri = Uri.tryParse(value);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty ||
          !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
        return 'أدخل رابطاً صحيحاً يبدأ بـ http أو https';
      }
    }
    if (normalized.contains('نسبة') || normalized.contains('percent')) {
      final number = double.tryParse(value.replaceAll(',', '.'));
      if (number == null || number < 0 || number > 100) return 'أدخل نسبة بين 0 و100';
    }
    if (normalized.contains('مبلغ') || normalized.contains('عدد') || normalized.contains('درجة') ||
        normalized.contains('سعر') || normalized.contains('رصيد') || normalized.contains('amount') ||
        normalized.contains('number') || normalized.contains('price')) {
      final number = double.tryParse(value.replaceAll(',', '.'));
      if (number == null || number < 0) return 'أدخل قيمة رقمية صحيحة غير سالبة';
    }
    return null;
  }

  Future<void> _addRecord() async {
    final controllers = List.generate(widget.module.fields.length, (_) => TextEditingController());
    final formKey = GlobalKey<FormState>();
    final record = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إضافة سجل — ${widget.module.title}'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.module.fields.length; i++) ...[
                      TextFormField(
                        controller: controllers[i],
                        keyboardType: _keyboardTypeFor(widget.module.fields[i]),
                        obscureText: _isSecretField(widget.module.fields[i]),
                        textInputAction: i == widget.module.fields.length - 1 ? TextInputAction.done : TextInputAction.next,
                        decoration: InputDecoration(labelText: widget.module.fields[i], border: const OutlineInputBorder()),
                        validator: (value) => _validateField(widget.module.fields[i], value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, {
                  for (var i = 0; i < widget.module.fields.length; i++)
                    widget.module.fields[i]: controllers[i].text.trim(),
                });
              },
              child: const Text('إضافة محلية'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers) { controller.dispose(); }
    if (record != null && mounted) {
      setState(() { _records.insert(0, record); _saved = false; });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضيف السجل إلى بيانات المعاينة المحلية فقط.')),
      );
    }
  }

  Future<void> _editRecord(Map<String, String> existing) async {
    final controllers = [
      for (final field in widget.module.fields)
        TextEditingController(text: existing[field] ?? ''),
    ];
    final formKey = GlobalKey<FormState>();
    final updated = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تعديل سجل — ${widget.module.title}'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < widget.module.fields.length; i++) ...[
                      TextFormField(
                        controller: controllers[i],
                        keyboardType: _keyboardTypeFor(widget.module.fields[i]),
                        obscureText: _isSecretField(widget.module.fields[i]),
                        textInputAction: i == widget.module.fields.length - 1 ? TextInputAction.done : TextInputAction.next,
                        decoration: InputDecoration(labelText: widget.module.fields[i], border: const OutlineInputBorder()),
                        validator: (value) => _validateField(widget.module.fields[i], value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, {
                  for (var i = 0; i < widget.module.fields.length; i++)
                    widget.module.fields[i]: controllers[i].text.trim(),
                });
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
    for (final controller in controllers) { controller.dispose(); }
    if (updated != null && mounted) {
      setState(() {
        final index = _records.indexOf(existing);
        if (index >= 0) _records[index] = updated;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تحديث السجل في بيانات المعاينة المحلية فقط.')),
      );
    }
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
          const SizedBox(height: 12), Text('أقسام الواجهة', style: Theme.of(context).textTheme.titleMedium),
          for (final field in module.fields) Card(child: ListTile(leading: const Icon(Icons.view_list_outlined), title: Text(field), subtitle: const Text('قسم جاهز للربط في المرحلة التالية.'))),
        ]);
        final filteredRecords = _records.where((record) => record.values.any(
          (value) => value.toLowerCase().contains(_recordQuery.trim().toLowerCase()),
        )).toList();
        final recordsPanel = Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('سجلات تجريبية', style: Theme.of(context).textTheme.titleLarge)),
                Text('${_records.length} سجل'),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  key: const ValueKey('module-add-record'),
                  onPressed: _addRecord,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة سجل'),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('module-record-search'),
                onChanged: (value) => setState(() => _recordQuery = value),
                decoration: const InputDecoration(
                  labelText: 'ابحث في السجلات',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              if (filteredRecords.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Text('لا توجد سجلات مطابقة. جرّب عبارة أخرى أو أضف سجلاً جديداً.'),
                )
              else
                for (final record in filteredRecords)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(record.values.first),
                      subtitle: Text(record.entries.skip(1).map((e) => '${e.key}: ${e.value}').join(' • ')),
                      trailing: Wrap(
                        spacing: 0,
                        children: [
                          IconButton(
                            tooltip: 'تعديل في المعاينة',
                            onPressed: () => _editRecord(record),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'حذف من المعاينة',
                            onPressed: () {
                              setState(() => _records.remove(record));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم الحذف من بيانات المعاينة المحلية فقط.')),
                              );
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 4),
              const Text('هذه السجلات افتراضية ومؤقتة داخل الشاشة؛ لا تُحفظ في الخادم أو قاعدة بيانات.',
                style: TextStyle(color: Colors.grey)),
            ]),
          ),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: overview),
                  const SizedBox(width: 16),
                  Expanded(child: form),
                ])
              : Column(children: [overview, const SizedBox(height: 14), form]),
            const SizedBox(height: 16),
            recordsPanel,
          ]),
        );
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
