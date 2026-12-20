import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import 'creator_review_queue_page.dart';
import 'course_review_queue_page.dart';
import 'subscription_plans_page.dart';
import 'creator_payout_requests_page.dart';
import 'educator_affiliation_review_page.dart';
import 'institution_directory_page.dart';
import 'global_payment_orders_page.dart';
import 'student_wallet_credit_page.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _auth = AuthService();
  final _academyId = TextEditingController();
  final _institutionSlug = TextEditingController();
  final _institutionLegalName = TextEditingController();
  final _institutionNameAr = TextEditingController();
  final _institutionNameEn = TextEditingController();
  final _institutionOwnerEmail = TextEditingController();
  final _institutionCountryCode = TextEditingController();
  final _academyAr = TextEditingController();
  final _academyEn = TextEditingController();
  final _courseAcademy = TextEditingController();
  final _courseId = TextEditingController();
  final _courseTitleAr = TextEditingController();
  final _courseTitleEn = TextEditingController();
  final _courseDescriptionAr = TextEditingController();
  final _courseDescriptionEn = TextEditingController();
  final _subjectId = TextEditingController();
  final _contentDomain = TextEditingController();
  final _instructionLocales = TextEditingController(text: 'ar');
  final _targetLocales = TextEditingController();
  final _bridgeLocales = TextEditingController();
  final _terminologyLocales = TextEditingController();
  final _proficiencyFramework = TextEditingController();
  final _targetLevel = TextEditingController();
  final _priceMinor = TextEditingController(text: '0');
  final _currency = TextEditingController(text: 'USD');
  String _stage = 'professional';
  String _registrationMode = 'approval';
  String _learningKind = 'academic_subject';
  String _deliveryMode = 'self_paced';
  bool _isFree = true;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _academyId.dispose();
    _institutionSlug.dispose();
    _institutionLegalName.dispose();
    _institutionNameAr.dispose();
    _institutionNameEn.dispose();
    _institutionOwnerEmail.dispose();
    _institutionCountryCode.dispose();
    _academyAr.dispose();
    _academyEn.dispose();
    _courseAcademy.dispose();
    _courseId.dispose();
    _courseTitleAr.dispose();
    _courseTitleEn.dispose();
    _courseDescriptionAr.dispose();
    _courseDescriptionEn.dispose();
    _subjectId.dispose();
    _contentDomain.dispose();
    _instructionLocales.dispose();
    _targetLocales.dispose();
    _bridgeLocales.dispose();
    _terminologyLocales.dispose();
    _proficiencyFramework.dispose();
    _targetLevel.dispose();
    _priceMinor.dispose();
    _currency.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final t = await _auth.ensureAccessToken();
    if (t == null || t.isEmpty) throw Exception('سجّل الدخول أولاً بصلاحية إدارة.');
    return t;
  }

  Future<void> _clearExpiredSession(http.Response response) async {
    if (response.statusCode != 401) return;
    await _auth.clearToken();
    throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
  }

  Future<void> _createAcademy() async {
    if (_busy || !mounted) return;
    if (_academyId.text.trim().isEmpty || _academyAr.text.trim().isEmpty || _academyEn.text.trim().isEmpty) {
      setState(() { _message = 'أدخل رمز الأكاديمية والاسم بالعربية والإنجليزية.'; _messageIsError = true; });
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _token();
      if (!mounted) return;
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'id': _academyId.text.trim(),
          'title': {'ar': _academyAr.text.trim(), 'en': _academyEn.text.trim()},
          'stage': _stage,
          'registrationMode': _registrationMode,
        }),
      ).timeout(const Duration(seconds: 20));
      await _clearExpiredSession(response);
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception((body is Map ? body['code'] ?? body['title'] : null) ??
            'تعذر إنشاء الأكاديمية (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء الأكاديمية ${_academyId.text.trim()}';
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _createInstitution() async {
    if (_busy || !mounted) return;
    if (_institutionSlug.text.trim().isEmpty ||
        _institutionLegalName.text.trim().isEmpty ||
        _institutionNameAr.text.trim().isEmpty ||
        _institutionNameEn.text.trim().isEmpty ||
        _institutionOwnerEmail.text.trim().isEmpty) {
      setState(() {
        _message = 'أدخل رمز المؤسسة واسمها باللغتين وبريد مالك المؤسسة.';
        _messageIsError = true;
      });
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _token();
      if (!mounted) return;
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/institutions'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'slug': _institutionSlug.text.trim().toLowerCase(),
          'legalName': _institutionLegalName.text.trim(),
          'displayName': {
            'ar': _institutionNameAr.text.trim(),
            'en': _institutionNameEn.text.trim(),
          },
          'countryCode': _institutionCountryCode.text.trim().isEmpty
              ? null
              : _institutionCountryCode.text.trim().toUpperCase(),
          'ownerEmail': _institutionOwnerEmail.text.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
      await _clearExpiredSession(response);
      if (response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception((body is Map ? body['code'] ?? body['title'] : null) ??
            'تعذر إنشاء المؤسسة (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إنشاء المؤسسة وتعيين مالكها الأول.';
        _messageIsError = false;
        _institutionSlug.clear();
        _institutionLegalName.clear();
        _institutionNameAr.clear();
        _institutionNameEn.clear();
        _institutionOwnerEmail.clear();
        _institutionCountryCode.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> _parseLocales(String raw, String label) {
    final values = raw.split(RegExp(r'[,;]'))
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
    final localePattern = RegExp(r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$');
    if (values.any((value) => !localePattern.hasMatch(value))) {
      throw Exception('رمز لغة غير صالح في حقل $label. استخدم رموزاً مثل ar أو en أو tr-TR.');
    }
    return values;
  }

  Future<void> _createCourse() async {
    if (_busy || !mounted) return;
    if (_courseAcademy.text.trim().isEmpty || _courseId.text.trim().isEmpty || _courseTitleAr.text.trim().isEmpty || _courseTitleEn.text.trim().isEmpty) {
      setState(() { _message = 'أدخل رمز الأكاديمية ورمز الدورة والعنوان بالعربية والإنجليزية.'; _messageIsError = true; });
      return;
    }
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(_courseId.text.trim())) {
      setState(() { _message = 'رمز الدورة يجب أن يبدأ بحرف أو رقم، ويمكن أن يحتوي على الشرطة والشرطة السفلية فقط.'; _messageIsError = true; });
      return;
    }
    late final List<String> instructionLocales;
    late final List<String> targetLocales;
    late final List<String> bridgeLocales;
    late final List<String> terminologyLocales;
    try {
      instructionLocales = _parseLocales(_instructionLocales.text, 'لغات الشرح');
      targetLocales = _parseLocales(_targetLocales.text, 'اللغات المستهدفة');
      bridgeLocales = _parseLocales(_bridgeLocales.text, 'اللغات الوسيطة');
      terminologyLocales = _parseLocales(_terminologyLocales.text, 'لغات المصطلحات');
      if (instructionLocales.isEmpty) throw Exception('أدخل لغة شرح واحدة على الأقل.');
      if (_learningKind == 'language' && targetLocales.isEmpty) {
        throw Exception('دورات تعلم اللغات تحتاج إلى لغة مستهدفة واحدة على الأقل.');
      }
    } catch (error) {
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
      return;
    }
    final domain = _contentDomain.text.trim().isEmpty
        ? switch (_learningKind) {
            'language' => 'language_learning',
            'office_skill' => 'office_productivity',
            'software_training' => 'software_training',
            'academic_subject' => 'academic_subject',
            'vocational_training' => 'vocational_training',
            'certification' => 'certification',
            _ => 'general',
          }
        : _contentDomain.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(domain)) {
      setState(() {
        _message = 'مجال الدورة يجب أن يكون رمزاً لاتينياً صغيراً مثل accounting أو office_productivity.';
        _messageIsError = true;
      });
      return;
    }
    if (!_isFree && (int.tryParse(_priceMinor.text.trim()) == null || int.parse(_priceMinor.text.trim()) <= 0)) {
      setState(() { _message = 'أدخل سعراً صحيحاً أكبر من صفر.'; _messageIsError = true; });
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final token = await _token();
      if (!mounted) return;
      final academyId = _courseAcademy.text.trim();
      final amount = int.tryParse(_priceMinor.text.trim()) ?? 0;
      final pricing = _isFree
          ? {'isFree': true, 'amountMinor': 0, 'currencyCode': _currency.text.trim().isEmpty ? 'USD' : _currency.text.trim().toUpperCase()}
          : {
              'isFree': false,
              'amountMinor': amount,
              'currencyCode': _currency.text.trim().isEmpty ? 'USD' : _currency.text.trim().toUpperCase(),
            };
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(academyId)}/courses'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'documentType': 'course',
          'id': _courseId.text.trim(),
          'slug': _courseId.text.trim().toLowerCase().replaceAll('_', '-'),
          'title': {'ar': _courseTitleAr.text.trim(), 'en': _courseTitleEn.text.trim()},
          'description': {
            'ar': _courseDescriptionAr.text.trim(),
            'en': _courseDescriptionEn.text.trim(),
          },
          'academic': {
            'stage': _stage,
            'subjectId': _subjectId.text.trim().isEmpty
                ? _courseId.text.trim()
                : _subjectId.text.trim(),
          },
          'delivery': {'mode': _deliveryMode, 'liveProvider': null},
          'language': instructionLocales.first,
          'supportedLanguages': {
            ...instructionLocales,
            ...targetLocales,
            ...bridgeLocales,
            ...terminologyLocales,
          }.toList(),
          'contentDomain': domain,
          'learningProfile': {
            'kind': _learningKind,
            'instructionLocales': instructionLocales,
            'targetLocales': targetLocales,
            'bridgeLocales': bridgeLocales,
            'terminologyLocales': terminologyLocales,
            'proficiencyFramework': _proficiencyFramework.text.trim().isEmpty
                ? null
                : _proficiencyFramework.text.trim(),
            'targetLevel': _targetLevel.text.trim().isEmpty
                ? null
                : _targetLevel.text.trim(),
          },
          'pricing': pricing,
          'levelRefs': <Map<String, dynamic>>[],
        }),
      ).timeout(const Duration(seconds: 20));
      await _clearExpiredSession(response);
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        throw Exception((body is Map ? body['code'] ?? body['title'] : null) ??
            'تعذر إنشاء الدورة (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _message = _isFree
            ? 'تم إنشاء الدورة المجانية ${_courseId.text.trim()} في $academyId'
            : 'تم إنشاء الدورة المدفوعة ${_courseId.text.trim()} ($amount ${_currency.text}) في $academyId';
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('لوحة الإدارة العامة')),
        body: ListView(
          padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 20),
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.centerRight,
                  end: Alignment.bottomLeft,
                  colors: [Color(0xFF173B68), Color(0xFF2457A7), Color(0xFF168C83)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'مركز إدارة المنصة',
                          style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'إدارة الأكاديميات والمؤسسات والدورات وطلبات المراجعة والمدفوعات من لوحة موحدة.',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 42),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('مراكز الإدارة والمتابعة', style: Theme.of(context).textTheme.titleLarge),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.rule_folder_outlined),
                title: const Text('مراجعة الدورات واعتماد النشر'),
                subtitle: const Text('فحص الدورات غير المنشورة واعتمادها أو رفضها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CourseReviewQueuePage(),
                  ),
                ),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: const Text('مراجعة طلبات منشئي المحتوى'),
                subtitle: const Text('اعتماد أو رفض طلبات إنشاء مساحات المنشئين'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CreatorReviewQueuePage(),
                  ),
                ),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.how_to_reg_outlined),
                title: const Text('مراجعة طلبات انتساب المدرّسين'),
                subtitle: const Text('اعتماد أو رفض طلبات انضمام المدرّسين إلى الأكاديميات'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const EducatorAffiliationReviewPage(),
                )),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: const Text('مراجعة طلبات سحب أرباح المنشئين'),
                subtitle: const Text('مراجعة الطلبات واعتمادها وتسجيل مرجع التحويل'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const CreatorPayoutRequestsPage(),
                )),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.add_card_outlined),
                title: const Text('إضافة رصيد لمحفظة طالب'),
                subtitle: const Text('تسجيل إضافة رصيد معتمدة مع سبب ومرجع مالي'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const StudentWalletCreditPage(),
                )),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.account_balance_outlined),
                title: const Text('إدارة المؤسسات التعليمية'),
                subtitle: const Text('عرض المؤسسات وتعليقها وإعادة تفعيلها وأرشفتها'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const InstitutionDirectoryPage(),
                )),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: const Text('مركز طلبات الدفع لجميع الأكاديميات'),
                subtitle: const Text('استعراض طلبات الدفع اليدوي حسب الأكاديمية ومراجعة إثباتات السداد'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const GlobalPaymentOrdersPage(),
                )),
              ),
            ),
            Card(
              elevation: 0,
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: Color(0xFFE5EAF1)),
              ),
              child: ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: const Text('خطط الاشتراك والأسعار'),
                subtitle: const Text('إدارة الخطط والأسعار حسب البلد والعملة وقناة الشراء'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const SubscriptionPlansPage(),
                )),
              ),
            ),

            const SizedBox(height: 20),
            Text('إنشاء الكيانات والمحتوى', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 5),
            Text(
              'تظهر النماذج التالية للمسؤول المخوّل فقط، وتُحفظ البيانات عبر واجهة الخادم.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF718096)),
            ),
            const SizedBox(height: 12),
            Text('إنشاء مؤسسة تعليمية', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('يُنشئ هذا الإجراء مؤسسة مستقلة ويمنح حساباً موجوداً صلاحية المالك الأول.'),
            const SizedBox(height: 12),
            TextField(
              controller: _institutionSlug,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'رمز المؤسسة (slug)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionLegalName,
              decoration: const InputDecoration(labelText: 'الاسم القانوني', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionNameAr,
              decoration: const InputDecoration(labelText: 'الاسم المعروض بالعربية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionNameEn,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'Display name (English)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionCountryCode,
              textDirection: TextDirection.ltr,
              maxLength: 2,
              decoration: const InputDecoration(labelText: 'رمز الدولة (اختياري، مثل GB)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _institutionOwnerEmail,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'بريد مالك المؤسسة (حساب مسجّل)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('admin-create-institution'),
              onPressed: _busy ? null : _createInstitution,
              icon: const Icon(Icons.add_business_outlined),
              label: const Text('إنشاء المؤسسة وتعيين المالك'),
            ),
            const Divider(height: 40),
            Text('إنشاء أكاديمية', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _academyId,
              decoration: const InputDecoration(labelText: 'رمز الأكاديمية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _academyAr,
              decoration: const InputDecoration(labelText: 'الاسم بالعربية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _academyEn,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'Academy name (English)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _stage,
              decoration: const InputDecoration(labelText: 'المرحلة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'basic', child: Text('أساسي')),
                DropdownMenuItem(value: 'secondary', child: Text('ثانوي')),
                DropdownMenuItem(value: 'university', child: Text('جامعي')),
                DropdownMenuItem(value: 'professional', child: Text('مهني')),
              ],
              onChanged: (v) => setState(() => _stage = v ?? 'professional'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _registrationMode,
              decoration: const InputDecoration(
                labelText: 'سياسة التسجيل',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'open', child: Text('تسجيل مباشر')),
                DropdownMenuItem(value: 'approval', child: Text('يتطلب موافقة الإدارة')),
                DropdownMenuItem(value: 'invite_only', child: Text('بدعوة فقط')),
              ],
              onChanged: (v) => setState(() => _registrationMode = v ?? 'approval'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('admin-create-academy'),
              onPressed: _busy ? null : _createAcademy,
              child: const Text('إنشاء الأكاديمية'),
            ),
            const Divider(height: 40),
            Text('إنشاء دورة', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('admin-course-academy'),
              controller: _courseAcademy,
              decoration: const InputDecoration(labelText: 'رمز الأكاديمية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('admin-course-id'),
              controller: _courseId,
              decoration: const InputDecoration(labelText: 'رمز الدورة', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('admin-course-title-ar'),
              controller: _courseTitleAr,
              decoration: const InputDecoration(labelText: 'عنوان الدورة بالعربية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('admin-course-title-en'),
              controller: _courseTitleEn,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'Course title (English)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _courseDescriptionAr,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'وصف الدورة بالعربية', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _courseDescriptionEn,
              textDirection: TextDirection.ltr,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Course description (English)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _subjectId,
              decoration: const InputDecoration(
                labelText: 'رمز المادة أو التخصص (اختياري، الافتراضي رمز الدورة)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _contentDomain,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'مجال المحتوى (مثال: language_learning أو accounting أو office_productivity)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('admin-course-learning-kind'),
              value: _learningKind,
              decoration: const InputDecoration(labelText: 'نوع التعلم', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'language', child: Text('تعلم اللغات')),
                DropdownMenuItem(value: 'office_skill', child: Text('مهارات مكتبية وExcel')),
                DropdownMenuItem(value: 'software_training', child: Text('تدريب برمجي وتقني')),
                DropdownMenuItem(value: 'academic_subject', child: Text('مادة أكاديمية')),
                DropdownMenuItem(value: 'vocational_training', child: Text('تدريب مهني')),
                DropdownMenuItem(value: 'certification', child: Text('تحضير لشهادة مهنية')),
                DropdownMenuItem(value: 'other', child: Text('نوع آخر')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _learningKind = value ?? 'academic_subject'),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('admin-course-instruction-locales'),
              controller: _instructionLocales,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'لغات الشرح (رموز مفصولة بفواصل، مثال: ar,en)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('admin-course-target-locales'),
              controller: _targetLocales,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'اللغات المستهدفة (مطلوبة لدورات اللغات، مثال: tr)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _bridgeLocales,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'اللغات الوسيطة (اختياري، مثال: en)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _terminologyLocales,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'لغات المصطلحات (اختياري)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _proficiencyFramework,
              decoration: const InputDecoration(labelText: 'إطار المستوى (مثل CEFR) — اختياري', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _targetLevel,
              decoration: const InputDecoration(labelText: 'المستوى المستهدف (مثل A1 أو مبتدئ) — اختياري', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const ValueKey('admin-course-delivery-mode'),
              value: _deliveryMode,
              decoration: const InputDecoration(labelText: 'طريقة تقديم الدورة', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'self_paced', child: Text('تعلم ذاتي')),
                DropdownMenuItem(value: 'instructor_led', child: Text('بإشراف المدرّس')),
                DropdownMenuItem(value: 'blended', child: Text('مدمج')),
                DropdownMenuItem(value: 'live_online', child: Text('مباشر عبر الإنترنت')),
              ],
              onChanged: _busy ? null : (value) => setState(() => _deliveryMode = value ?? 'self_paced'),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              title: const Text('دورة مجانية'),
              value: _isFree,
              onChanged: (v) => setState(() => _isFree = v),
            ),
            if (!_isFree) ...[
              TextField(
                controller: _priceMinor,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'السعر (أصغر وحدة، مثال: 1000 = 10.00)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _currency,
                decoration: const InputDecoration(
                  labelText: 'العملة (USD / SAR / ...)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('admin-create-course'),
              onPressed: _busy ? null : _createCourse,
              child: Text(_isFree ? 'إنشاء دورة مجانية' : 'إنشاء دورة مدفوعة'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(
                _message!,
                style: TextStyle(
                  color: _messageIsError
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                );
              },
              child: const Text('إدارة الحساب / تسجيل الدخول'),
            ),
          ],
        ),
      ),
    );
  }
}
