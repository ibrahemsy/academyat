import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class InstitutionWorkspacePage extends StatefulWidget {
  const InstitutionWorkspacePage({
    this.loadInstitutions,
    this.loadInvitations,
    this.acceptInvitation,
    this.declineInvitation,
    this.buildInstitutionDetail,
    super.key,
  });

  /// Optional data sources for deterministic previews and widget tests.
  final Future<List<Map<String, dynamic>>> Function()? loadInstitutions;
  final Future<List<Map<String, dynamic>>> Function()? loadInvitations;
  final Future<void> Function(String institutionId)? acceptInvitation;
  final Future<void> Function(String institutionId)? declineInvitation;
  final Widget Function(Map<String, dynamic> institution)? buildInstitutionDetail;

  @override
  State<InstitutionWorkspacePage> createState() => _InstitutionWorkspacePageState();
}

class _InstitutionWorkspacePageState extends State<InstitutionWorkspacePage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _institutions;
  late Future<List<Map<String, dynamic>>> _invitations;

  @override
  void initState() {
    super.initState();
    _institutions = _load();
    _invitations = _loadInvitations();
  }

  Future<List<Map<String, dynamic>>> _load() {
    return widget.loadInstitutions?.call() ?? _loadFromApi();
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل المؤسسات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) {
      throw const FormatException('صيغة قائمة المؤسسات غير صحيحة');
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadInvitations() async {
    if (widget.loadInvitations != null) return widget.loadInvitations!.call();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/invitations/me'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دعوات المؤسسات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة الدعوات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _acceptInvitation(Map<String, dynamic> invitation) async {
    final id = invitation['institutionId']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      if (widget.acceptInvitation != null) {
        await widget.acceptInvitation!(id);
        if (!mounted) return;
        setState(() {
          _institutions = _load();
          _invitations = _loadInvitations();
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم قبول الدعوة وإضافة المؤسسة إلى عضوياتك.')),
        );
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/institutions/$id/invitations/accept'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر قبول الدعوة (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _institutions = _load();
        _invitations = _loadInvitations();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم قبول الدعوة وإضافة المؤسسة إلى عضوياتك.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _declineInvitation(Map<String, dynamic> invitation) async {
    final id = invitation['institutionId']?.toString() ?? '';
    if (id.isEmpty) return;
    try {
      if (widget.declineInvitation != null) {
        await widget.declineInvitation!(id);
      } else {
        final token = await _auth.ensureAccessToken();
        if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
        final response = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/institutions/$id/invitations/decline'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception('تعذر رفض الدعوة (HTTP ${response.statusCode})');
        }
      }
      if (!mounted) return;
      setState(() {
        _institutions = _load();
        _invitations = _loadInvitations();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم رفض الدعوة.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  String _displayName(Map<String, dynamic> institution) {
    final value = institution['displayName'];
    if (value is Map) {
      final localized = (value['ar'] ?? value['en'] ?? '').toString().trim();
      if (localized.isNotEmpty) return localized;
    } else if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return institution['legalName']?.toString() ??
        institution['slug']?.toString() ??
        institution['institutionId']?.toString() ??
        'مؤسسة تعليمية';
  }

  Future<void> _openLogin() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AuthPage()),
    );
    if (mounted) setState(() {
      _institutions = _load();
      _invitations = _loadInvitations();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة إدارة المؤسسات'),
          actions: [
            IconButton(
              tooltip: 'تحديث المؤسسات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() {
                _institutions = _load();
                _invitations = _loadInvitations();
              }),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _institutions,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final message = snapshot.error
                  .toString()
                  .replaceFirst('Exception: ', '');
              final requiresAuthentication =
                  message.contains('سجّل الدخول') || message.contains('انتهت الجلسة');
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.account_balance_outlined, size: 44),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => setState(() => _institutions = _load()),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                            if (requiresAuthentication)
                              OutlinedButton.icon(
                                onPressed: _openLogin,
                                icon: const Icon(Icons.login),
                                label: const Text('تسجيل الدخول'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final list = snapshot.data ?? [];
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: _invitations,
                  builder: (context, invitationSnapshot) {
                    final invitations = invitationSnapshot.data ?? [];
                    if (invitationSnapshot.connectionState == ConnectionState.waiting) {
                      return const LinearProgressIndicator();
                    }
                    if (invitationSnapshot.hasError) {
                      return Text(
                        'تعذر تحميل الدعوات: ${invitationSnapshot.error}',
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      );
                    }
                    if (invitations.isEmpty) return const SizedBox.shrink();
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('دعوات المؤسسات', style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            for (final invitation in invitations)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.mark_email_unread_outlined),
                                title: Text(_displayName(invitation)),
                                subtitle: Text(
                                  'الصلاحية: ${invitation['role'] ?? ''} • '
                                  'من: ${invitation['invitedByEmail'] ?? 'إدارة المؤسسة'}'
                                  '${invitation['expiresAt'] == null ? '' : ' • تنتهي: ${invitation['expiresAt']}'}',
                                ),
                                trailing: Wrap(
                                  spacing: 8,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () => _declineInvitation(invitation),
                                      child: const Text('رفض'),
                                    ),
                                    FilledButton(
                                      onPressed: () => _acceptInvitation(invitation),
                                      child: const Text('قبول'),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                if (list.isEmpty) ...[
                  const SizedBox(height: 20),
                  const Center(child: Text('لا توجد عضويات مؤسسات نشطة لهذا الحساب.')),
                  const SizedBox(height: 8),
                  const Center(child: Text('ستظهر المؤسسات هنا بعد قبول الدعوة أو تعيينك مالكاً لها.')),
                ],
                Text(
                  'المؤسسات التي تنتمي إليها',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                for (final institution in list)
                  Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.account_balance_outlined),
                      ),
                      title: Text(_displayName(institution)),
                      subtitle: Text(
                        '${institution['legalName'] ?? institution['slug'] ?? ''} • '
                        '${institution['role'] ?? ''} • '
                        '${institution['institutionStatus'] ?? ''}',
                      ),
                      trailing: const Icon(Icons.chevron_left),
                      onTap: () {
                        final id = institution['institutionId']?.toString() ?? '';
                        if (id.isEmpty) return;
                        Navigator.of(context)
                            .push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    widget.buildInstitutionDetail?.call(institution) ??
                                    InstitutionDetailPage(
                                      institutionId: id,
                                      institutionName: _displayName(institution),
                                      role: institution['role']?.toString() ?? '',
                                      legalName: institution['legalName']?.toString() ?? '',
                                      displayName: institution['displayName'] is Map
                                          ? Map<String, dynamic>.from(
                                              institution['displayName'] as Map,
                                            )
                                          : <String, dynamic>{'ar': _displayName(institution)},
                                      countryCode: institution['countryCode']?.toString(),
                                    ),
                              ),
                            )
                            .then((_) {
                              if (!mounted) return;
                              setState(() => _institutions = _load());
                            });
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class InstitutionDetailPage extends StatefulWidget {
  const InstitutionDetailPage({
    required this.institutionId,
    required this.institutionName,
    required this.role,
    required this.legalName,
    required this.displayName,
    this.countryCode,
    this.loadOverviewReport,
    this.loadCourseReport,
    this.loadCourseProgressReport,
    this.loadAssessmentPerformanceReport,
    this.loadEnrollmentTrendReport,
    this.loadMembers,
    this.loadAcademies,
    this.resendInvitation,
    super.key,
  });

  final String institutionId;
  final String institutionName;
  final String role;
  final String legalName;
  final Map<String, dynamic> displayName;
  final String? countryCode;
  final Future<Map<String, dynamic>> Function()? loadOverviewReport;
  final Future<List<Map<String, dynamic>>> Function()? loadCourseReport;
  final Future<List<Map<String, dynamic>>> Function()? loadCourseProgressReport;
  final Future<List<Map<String, dynamic>>> Function()? loadAssessmentPerformanceReport;
  final Future<List<Map<String, dynamic>>> Function()? loadEnrollmentTrendReport;
  final Future<List<Map<String, dynamic>>> Function()? loadMembers;
  final Future<List<Map<String, dynamic>>> Function()? loadAcademies;
  final Future<void> Function(String memberUserId)? resendInvitation;

  @override
  State<InstitutionDetailPage> createState() => _InstitutionDetailPageState();
}

class _InstitutionDetailPageState extends State<InstitutionDetailPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _members;
  late Future<List<Map<String, dynamic>>> _academies;
  late Future<Map<String, dynamic>> _report;
  late Future<List<Map<String, dynamic>>> _courseReport;
  late Future<List<Map<String, dynamic>>> _courseProgressReport;
  late Future<List<Map<String, dynamic>>> _assessmentPerformanceReport;
  late Future<List<Map<String, dynamic>>> _enrollmentTrendReport;

  bool get _canManageMembers =>
      widget.role == 'institution_owner' || widget.role == 'institution_admin';

  bool get _canManageAcademies =>
      _canManageMembers || widget.role == 'institution_academic_manager';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _members = _loadCollection('members');
    _academies = _loadCollection('academies');
    _report = _loadOverviewReport();
    _courseReport = _loadCourseReport();
    _courseProgressReport = _loadCourseProgressReport();
    _assessmentPerformanceReport = _loadAssessmentPerformanceReport();
    _enrollmentTrendReport = _loadEnrollmentTrendReport();
  }

  Future<List<Map<String, dynamic>>> _loadCourseReport() async {
    if (widget.loadCourseReport != null) return widget.loadCourseReport!.call();
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/reports/courses'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض التقرير.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل تقرير الدورات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة تقرير الدورات غير صحيحة');
    return decoded.whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadCourseProgressReport() async {
    if (widget.loadCourseProgressReport != null) {
      return widget.loadCourseProgressReport!.call();
    }
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/reports/course-progress'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض التقرير.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل تقرير تقدم الدروس (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة تقرير تقدم الدروس غير صحيحة');
    return decoded.whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadAssessmentPerformanceReport() async {
    if (widget.loadAssessmentPerformanceReport != null) {
      return widget.loadAssessmentPerformanceReport!.call();
    }
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/reports/assessment-performance'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض التقرير.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل تقرير أداء الاختبارات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة تقرير أداء الاختبارات غير صحيحة');
    return decoded.whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value)).toList();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollmentTrendReport() async {
    if (widget.loadEnrollmentTrendReport != null) {
      return widget.loadEnrollmentTrendReport!.call();
    }
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/reports/enrollment-trend'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض التقرير.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الاتجاه الشهري (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة الاتجاه الشهري غير صحيحة');
    return decoded.whereType<Map>()
        .map((value) => Map<String, dynamic>.from(value)).toList();
  }

  Future<Map<String, dynamic>> _loadOverviewReport() async {
    if (widget.loadOverviewReport != null) return widget.loadOverviewReport!.call();
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/reports/overview'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض التقرير.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل التقرير (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة التقرير غير صحيحة');
    return Map<String, dynamic>.from(decoded);
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  Future<List<Map<String, dynamic>>> _loadCollection(String collection) async {
    if (collection == 'members' && widget.loadMembers != null) {
      return widget.loadMembers!.call();
    }
    if (collection == 'academies' && widget.loadAcademies != null) {
      return widget.loadAcademies!.call();
    }
    final token = await _token();
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/$collection'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) throw Exception('ليس لديك صلاحية لعرض هذه البيانات.');
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل البيانات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('صيغة البيانات غير صحيحة');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<void> _send(String method, String path, {Map<String, dynamic>? body}) async {
    final token = await _token();
    final uri = Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/$path');
    final headers = {
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    };
    late http.Response response;
    switch (method) {
      case 'PUT':
        response = await http.put(uri, headers: headers, body: jsonEncode(body));
        break;
      case 'DELETE':
        response = await http.delete(uri, headers: headers);
        break;
      default:
        throw StateError('Unsupported institution request method');
    }
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var code = 'تعذر تنفيذ العملية (HTTP ${response.statusCode})';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['code'] != null) code = decoded['code'].toString();
      } catch (_) {}
      throw Exception(code);
    }
  }

  Future<void> _showMessage(String message, {bool error = false}) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: error ? Colors.red.shade700 : null),
    );
  }

  Future<void> _editProfile() async {
    final legalName = TextEditingController(text: widget.legalName);
    final arabicName = TextEditingController(
      text: (widget.displayName['ar'] ?? widget.institutionName).toString(),
    );
    final englishName = TextEditingController(
      text: (widget.displayName['en'] ?? '').toString(),
    );
    final country = TextEditingController(text: widget.countryCode ?? '');
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعديل بيانات المؤسسة'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: legalName,
                  decoration: const InputDecoration(labelText: 'الاسم القانوني'),
                ),
                TextField(
                  controller: arabicName,
                  decoration: const InputDecoration(labelText: 'الاسم المعروض بالعربية'),
                ),
                TextField(
                  controller: englishName,
                  decoration: const InputDecoration(labelText: 'الاسم المعروض بالإنجليزية'),
                ),
                TextField(
                  controller: country,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 2,
                  decoration: const InputDecoration(labelText: 'رمز الدولة (اختياري، حرفان)'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, {
              'legalName': legalName.text.trim(),
              'ar': arabicName.text.trim(),
              'en': englishName.text.trim(),
              'countryCode': country.text.trim().toUpperCase(),
            }),
            child: const Text('حفظ التغييرات'),
          ),
        ],
      ),
    );
    legalName.dispose();
    arabicName.dispose();
    englishName.dispose();
    country.dispose();
    if (result == null) return;
    if (result['legalName']!.length < 2 || result['ar']!.isEmpty) {
      await _showMessage('أدخل الاسم القانوني والاسم المعروض بالعربية.', error: true);
      return;
    }
    if (result['countryCode']!.isNotEmpty &&
        !RegExp(r'^[A-Z]{2}
    final email = TextEditingController();
    var role = 'institution_academic_manager';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('دعوة عضو إلى المؤسسة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: role,
                decoration: const InputDecoration(labelText: 'الصلاحية'),
                items: const [
                  DropdownMenuItem(value: 'institution_admin', child: Text('مدير مؤسسة')),
                  DropdownMenuItem(value: 'institution_academic_manager', child: Text('مدير أكاديمي')),
                  DropdownMenuItem(value: 'institution_finance', child: Text('مسؤول مالي')),
                  DropdownMenuItem(value: 'institution_viewer', child: Text('مطّلع')),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => role = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {'email': email.text.trim(), 'role': role}),
              child: const Text('إرسال الدعوة'),
            ),
          ],
        ),
      ),
    );
    email.dispose();
    if (result == null || result['email']!.isEmpty) return;
    try {
      await _send('PUT', 'members', body: result);
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('أُرسلت الدعوة. ستصبح العضوية فعالة بعد قبول صاحب الحساب لها.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _transferOwnership(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    final email = member['email']?.toString() ?? '';
    if (memberId.isEmpty || widget.role != 'institution_owner') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نقل ملكية المؤسسة'),
        content: Text(
          'سيصبح $email مالك المؤسسة الجديد، وستتحول صلاحيتك إلى مدير مؤسسة. '
          'لن تكون مالكاً بعد إتمام العملية. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد نقل الملكية'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/ownership/transfer'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'newOwnerUserId': memberId}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر نقل الملكية (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      await _showMessage('تم نقل الملكية. أصبحت صلاحيتك مدير مؤسسة.');
      Navigator.of(context).pop();
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _resendInvitation(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    if (memberId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إعادة إرسال الدعوة'),
        content: Text('إعادة إصدار دعوة جديدة إلى ${member['email']}؟ ستبدأ مهلة 30 يوماً من جديد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إعادة الإرسال')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (widget.resendInvitation != null) {
        await widget.resendInvitation!(memberId);
      } else {
        await _send('POST', 'members/${Uri.encodeComponent(memberId)}/resend-invitation');
      }
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('تم إصدار دعوة جديدة بصلاحية 30 يوماً.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _revokeMember(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    if (memberId.isEmpty) return;
    final isPendingInvitation = member['status'] == 'pending';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(isPendingInvitation ? 'إلغاء الدعوة' : 'سحب عضوية العضو'),
        content: Text(isPendingInvitation
            ? 'هل تريد إلغاء الدعوة المرسلة إلى ${member['email']}؟'
            : 'هل تريد سحب عضوية ${member['email']}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(isPendingInvitation ? 'إلغاء الدعوة' : 'سحب العضوية'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'members/${Uri.encodeComponent(memberId)}');
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage(isPendingInvitation ? 'تم إلغاء الدعوة.' : 'تم سحب العضوية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _linkAcademy() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/catalog/academies'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل قائمة الأكاديميات (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
      final linked = (await _academies)
          .map((academy) => academy['academyId']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final options = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          // The active-academy catalogue endpoint already filters suspended and draft rows.
          .where((academy) =>
              (academy['id']?.toString().isNotEmpty ?? false) &&
              !linked.contains(academy['id'].toString()))
          .toList();
      if (!mounted) return;
      if (options.isEmpty) {
        await _showMessage('لا توجد أكاديميات نشطة متاحة للربط حالياً.');
        return;
      }

      final search = TextEditingController();
      final selectedId = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = search.text.trim().toLowerCase();
            final filtered = options.where((academy) {
              final name = _name(academy['displayName'], academy['id'].toString());
              return name.toLowerCase().contains(query) ||
                  academy['id'].toString().toLowerCase().contains(query);
            }).toList();
            return AlertDialog(
              title: const Text('اختيار أكاديمية للربط'),
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: search,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'ابحث باسم الأكاديمية أو معرّفها',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 320,
                      child: filtered.isEmpty
                          ? const Center(child: Text('لا توجد نتائج مطابقة.'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final academy = filtered[index];
                                final id = academy['id'].toString();
                                return ListTile(
                                  leading: const Icon(Icons.school_outlined),
                                  title: Text(_name(academy['displayName'], id)),
                                  subtitle: Text('$id • ${academy['stage']}'),
                                  onTap: () => Navigator.pop(dialogContext, id),
                                );
                              },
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
              ],
            );
          },
        ),
      );
      search.dispose();
      if (selectedId == null || selectedId.isEmpty) return;
      await _send('PUT', 'academies/${Uri.encodeComponent(selectedId)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم ربط الأكاديمية بالمؤسسة.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _unlinkAcademy(Map<String, dynamic> academy) async {
    final academyId = academy['academyId']?.toString() ?? '';
    if (academyId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('فك ارتباط الأكاديمية'),
        content: Text('هل تريد فك ارتباط الأكاديمية $academyId؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('فك الارتباط')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'academies/${Uri.encodeComponent(academyId)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم فك ارتباط الأكاديمية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  String _name(dynamic value, String fallback) {
    if (value is Map) {
      final name = (value['ar'] ?? value['en'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    }
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return fallback;
  }

  Widget _courseEnrollmentReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('التسجيلات حسب الدورة',
                    style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'تحديث تقرير الدورات',
                  onPressed: () => setState(() => _courseReport = _loadCourseReport()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _courseReport,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: Padding(
                    padding: EdgeInsets.all(12), child: CircularProgressIndicator(),
                  ));
                }
                if (snapshot.hasError) {
                  return Text(snapshot.error.toString().replaceFirst('Exception: ', ''),
                      style: TextStyle(color: Theme.of(context).colorScheme.error));
                }
                final courses = snapshot.data ?? const <Map<String, dynamic>>[];
                if (courses.isEmpty) {
                  return const Text('لا توجد تسجيلات نشطة أو مكتملة ضمن الأكاديميات المرتبطة.');
                }
                return Column(
                  children: courses.map((course) {
                    final title = _name(course['courseTitle'],
                        course['courseId']?.toString() ?? 'دورة');
                    final active = (course['activeEnrollmentCount'] as num?)?.toInt() ?? 0;
                    final completed = (course['completedEnrollmentCount'] as num?)?.toInt() ?? 0;
                    final learners = (course['enrolledLearnerCount'] as num?)?.toInt() ?? 0;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(title),
                      subtitle: Text('$learners طالباً'),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('$active نشط'),
                          Text('$completed مكتمل',
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _courseProgressReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('تقدم الدروس المسجل حسب الدورة',
                    style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'تحديث تقرير تقدم الدروس',
                  onPressed: () => setState(
                      () => _courseProgressReport = _loadCourseProgressReport()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _courseProgressReport,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: Padding(
                    padding: EdgeInsets.all(12), child: CircularProgressIndicator(),
                  ));
                }
                if (snapshot.hasError) {
                  return Text(snapshot.error.toString().replaceFirst('Exception: ', ''),
                      style: TextStyle(color: Theme.of(context).colorScheme.error));
                }
                final courses = snapshot.data ?? const <Map<String, dynamic>>[];
                if (courses.isEmpty) {
                  return const Text('لا توجد سجلات تقدم دروس لهذه الدورات حتى الآن.');
                }
                return Column(
                  children: courses.map((course) {
                    final title = _name(course['courseTitle'],
                        course['courseId']?.toString() ?? 'دورة');
                    final average = (course['averageRecordedProgress'] as num?)?.toDouble() ?? 0;
                    final tracked = (course['trackedLessonRecords'] as num?)?.toInt() ?? 0;
                    final completed = (course['completedLessonRecords'] as num?)?.toInt() ?? 0;
                    final inProgress = (course['inProgressLessonRecords'] as num?)?.toInt() ?? 0;
                    final notStarted = (course['notStartedLessonRecords'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title, style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: (average / 100).clamp(0.0, 1.0).toDouble()),
                          const SizedBox(height: 4),
                          Text(
                            'متوسط السجلات: ${average.toStringAsFixed(1)}% • '
                            '$completed مكتمل • $inProgress قيد التنفيذ • '
                            '$notStarted لم يبدأ • $tracked سجل',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 6),
            Text(
              'المتوسط محسوب من سجلات الدروس الموجودة فقط، وليس نسبة إكمال المنهج الكامل.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _assessmentPerformanceReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('أداء الاختبارات حسب الدورة',
                    style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'تحديث تقرير الاختبارات',
                  onPressed: () => setState(() => _assessmentPerformanceReport =
                      _loadAssessmentPerformanceReport()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _assessmentPerformanceReport,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: Padding(
                    padding: EdgeInsets.all(12), child: CircularProgressIndicator(),
                  ));
                }
                if (snapshot.hasError) {
                  return Text(snapshot.error.toString().replaceFirst('Exception: ', ''),
                      style: TextStyle(color: Theme.of(context).colorScheme.error));
                }
                final courses = snapshot.data ?? const <Map<String, dynamic>>[];
                if (courses.isEmpty) {
                  return const Text('لا توجد محاولات اختبارات مقدمة ضمن الدورات المرتبطة.');
                }
                return Column(
                  children: courses.map((course) {
                    final total = (course['totalAttempts'] as num?)?.toInt() ?? 0;
                    final submitted = (course['submittedAttempts'] as num?)?.toInt() ?? 0;
                    final evaluated = (course['evaluatedAttempts'] as num?)?.toInt() ?? 0;
                    final passed = (course['passedAttempts'] as num?)?.toInt() ?? 0;
                    final passRate = (course['passRatePercent'] as num?)?.toDouble() ?? 0;
                    final average = (course['averageScorePercent'] as num?)?.toDouble() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(_name(course['courseTitle'],
                              course['courseId']?.toString() ?? 'دورة'),
                              style: Theme.of(context).textTheme.titleSmall),
                          Text('نجاح ${passRate.toStringAsFixed(1)}% • '
                              'متوسط الدرجات ${average.toStringAsFixed(1)}%'),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: (passRate / 100).clamp(0.0, 1.0).toDouble(),
                          ),
                          const SizedBox(height: 4),
                          Text('$passed ناجح من $evaluated محاولة مقيمة • '
                              '$submitted محاولة مقدمة • $total إجمالي المحاولات',
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
            const SizedBox(height: 6),
            Text('نسبة النجاح محسوبة من المحاولات المقدمة والمقيمة فقط؛ '
                'المحاولات غير المصححة لا تدخل في المقام.',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _enrollmentTrendReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('اتجاه التسجيلات خلال 12 شهراً',
                    style: Theme.of(context).textTheme.titleMedium)),
                IconButton(
                  tooltip: 'تحديث الاتجاه الشهري',
                  onPressed: () => setState(
                      () => _enrollmentTrendReport = _loadEnrollmentTrendReport()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _enrollmentTrendReport,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: Padding(
                    padding: EdgeInsets.all(12), child: CircularProgressIndicator(),
                  ));
                }
                if (snapshot.hasError) {
                  return Text(snapshot.error.toString().replaceFirst('Exception: ', ''),
                      style: TextStyle(color: Theme.of(context).colorScheme.error));
                }
                final months = snapshot.data ?? const <Map<String, dynamic>>[];
                if (months.isEmpty) return const Text('لا تتوفر بيانات شهرية لهذا النطاق.');
                final maximum = months.fold<int>(0, (current, month) {
                  final count = (month['enrollmentCount'] as num?)?.toInt() ?? 0;
                  return count > current ? count : current;
                });
                return Column(
                  children: months.map((month) {
                    final count = (month['enrollmentCount'] as num?)?.toInt() ?? 0;
                    final learners = (month['learnerCount'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(width: 76,
                              child: Text(month['month']?.toString() ?? '')),
                          Expanded(child: LinearProgressIndicator(
                            value: maximum == 0 ? 0.0 : count / maximum,
                          )),
                          const SizedBox(width: 10),
                          SizedBox(width: 78, child: Text('$count تسجيل • $learners طالب',
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.bodySmall)),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _overviewReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('مؤشرات المؤسسة', style: Theme.of(context).textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: 'تحديث التقرير',
                  onPressed: () => setState(() => _report = _loadOverviewReport()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            FutureBuilder<Map<String, dynamic>>(
              future: _report,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Text(
                    snapshot.error.toString().replaceFirst('Exception: ', ''),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  );
                }
                final data = snapshot.data ?? const <String, dynamic>{};
                int value(String key) => (data[key] as num?)?.toInt() ?? 0;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _reportMetric('الأكاديميات', value('academyCount'), Icons.school_outlined),
                    _reportMetric('الطلاب النشطون', value('activeLearnerCount'), Icons.people_outline),
                    _reportMetric('المدرسون النشطون', value('activeInstructorCount'), Icons.co_present_outlined),
                    _reportMetric('التسجيلات النشطة', value('activeEnrollmentCount'), Icons.menu_book_outlined),
                    _reportMetric('الدورات المكتملة', value('completedEnrollmentCount'), Icons.task_alt),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              'إحصاءات أكاديمية للأكاديميات المرتبطة فقط؛ لا تتضمن الإيرادات أو التسويات المالية.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _reportMetric(String label, int count, IconData icon) {
    return SizedBox(
      width: 150,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text('$count', style: Theme.of(context).textTheme.titleLarge),
        subtitle: Text(label),
      ),
    );
  }

  Widget _section({
    required String title,
    required Future<List<Map<String, dynamic>>> future,
    required Widget Function(Map<String, dynamic>) itemBuilder,
    Widget? action,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                if (action != null) action,
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Text(
                    snapshot.error.toString().replaceFirst('Exception: ', ''),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  );
                }
                final items = snapshot.data ?? [];
                if (items.isEmpty) return const Text('لا توجد سجلات حالياً.');
                return Column(children: items.map(itemBuilder).toList());
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.institutionName),
          actions: [
            if (_canManageMembers)
              IconButton(
                tooltip: 'تعديل بيانات المؤسسة',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _editProfile,
              ),
            IconButton(
              tooltip: 'تحديث البيانات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(_reload),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance, size: 36),
                title: Text(widget.institutionName),
                subtitle: Text('الصلاحية: ${widget.role}'),
              ),
            ),
            _overviewReport(),
            _courseEnrollmentReport(),
            _courseProgressReport(),
            _assessmentPerformanceReport(),
            _enrollmentTrendReport(),
            _section(
              title: 'أعضاء المؤسسة',
              future: _members,
              action: _canManageMembers
                  ? IconButton(
                      tooltip: 'دعوة عضو',
                      onPressed: _addMember,
                      icon: const Icon(Icons.person_add_alt_1),
                    )
                  : null,
              itemBuilder: (member) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(member['email']?.toString() ?? '—'),
                subtitle: Text(
                  '${member['role']} • ${member['status']}'
                  '${member['status'] == 'pending' && member['expiresAt'] != null ? ' • تنتهي: ${member['expiresAt']}' : ''}',
                ),
                trailing: Wrap(
                  spacing: 0,
                  children: [
                    if (_canManageMembers && member['status'] == 'pending')
                      IconButton(
                        tooltip: 'إعادة إرسال الدعوة',
                        icon: const Icon(Icons.mark_email_unread_outlined),
                        onPressed: () => _resendInvitation(member),
                      ),
                    if (widget.role == 'institution_owner' &&
                        member['role'] != 'institution_owner' &&
                        member['status'] == 'active')
                      IconButton(
                        tooltip: 'نقل الملكية إلى هذا العضو',
                        icon: const Icon(Icons.workspace_premium_outlined),
                        onPressed: () => _transferOwnership(member),
                      ),
                    if (_canManageMembers && member['role'] != 'institution_owner')
                      IconButton(
                        tooltip: member['status'] == 'pending' ? 'إلغاء الدعوة' : 'سحب العضوية',
                        icon: Icon(member['status'] == 'pending'
                            ? Icons.cancel_outlined
                            : Icons.person_remove_alt_1),
                        onPressed: () => _revokeMember(member),
                      ),
                  ],
                ),
              ),
            ),
            _section(
              title: 'الأكاديميات التابعة',
              future: _academies,
              action: _canManageAcademies
                  ? IconButton(
                      tooltip: 'ربط أكاديمية',
                      onPressed: _linkAcademy,
                      icon: const Icon(Icons.add_link),
                    )
                  : null,
              itemBuilder: (academy) {
                final id = academy['academyId']?.toString() ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.school_outlined),
                  title: Text(_name(academy['displayName'], id)),
                  subtitle: Text('$id • ${academy['stage']} • ${academy['status']}'),
                  trailing: _canManageAcademies
                      ? IconButton(
                          tooltip: 'فك ارتباط الأكاديمية',
                          icon: const Icon(Icons.link_off),
                          onPressed: () => _unlinkAcademy(academy),
                        )
                      : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
).hasMatch(result['countryCode']!)) {
      await _showMessage('رمز الدولة يجب أن يتكون من حرفين لاتينيين.', error: true);
      return;
    }
    try {
      final token = await _token();
      final response = await http.put(
        Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'legalName': result['legalName'],
          'displayName': {
            'ar': result['ar'],
            if (result['en']!.isNotEmpty) 'en': result['en'],
          },
          'countryCode': result['countryCode']!.isEmpty ? null : result['countryCode'],
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر حفظ بيانات المؤسسة (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      await _showMessage('تم تحديث بيانات المؤسسة.');
      Navigator.of(context).pop();
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _addMember() async {
    final email = TextEditingController();
    var role = 'institution_academic_manager';
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('دعوة عضو إلى المؤسسة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'البريد الإلكتروني للحساب'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: role,
                decoration: const InputDecoration(labelText: 'الصلاحية'),
                items: const [
                  DropdownMenuItem(value: 'institution_admin', child: Text('مدير مؤسسة')),
                  DropdownMenuItem(value: 'institution_academic_manager', child: Text('مدير أكاديمي')),
                  DropdownMenuItem(value: 'institution_finance', child: Text('مسؤول مالي')),
                  DropdownMenuItem(value: 'institution_viewer', child: Text('مطّلع')),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => role = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {'email': email.text.trim(), 'role': role}),
              child: const Text('إرسال الدعوة'),
            ),
          ],
        ),
      ),
    );
    email.dispose();
    if (result == null || result['email']!.isEmpty) return;
    try {
      await _send('PUT', 'members', body: result);
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('أُرسلت الدعوة. ستصبح العضوية فعالة بعد قبول صاحب الحساب لها.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _transferOwnership(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    final email = member['email']?.toString() ?? '';
    if (memberId.isEmpty || widget.role != 'institution_owner') return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نقل ملكية المؤسسة'),
        content: Text(
          'سيصبح $email مالك المؤسسة الجديد، وستتحول صلاحيتك إلى مدير مؤسسة. '
          'لن تكون مالكاً بعد إتمام العملية. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('تأكيد نقل الملكية'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/institutions/${widget.institutionId}/ownership/transfer'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'newOwnerUserId': memberId}),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر نقل الملكية (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      await _showMessage('تم نقل الملكية. أصبحت صلاحيتك مدير مؤسسة.');
      Navigator.of(context).pop();
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _revokeMember(Map<String, dynamic> member) async {
    final memberId = member['userId']?.toString() ?? '';
    if (memberId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('سحب عضوية العضو'),
        content: Text('هل تريد سحب عضوية ${member['email']}؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('سحب العضوية')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'members/${Uri.encodeComponent(memberId)}');
      if (mounted) setState(() => _members = _loadCollection('members'));
      await _showMessage('تم سحب العضوية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _linkAcademy() async {
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/catalog/academies'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل قائمة الأكاديميات (HTTP ${response.statusCode})');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('صيغة فهرس الأكاديميات غير صحيحة');
      final linked = (await _academies)
          .map((academy) => academy['academyId']?.toString() ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final options = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          // The active-academy catalogue endpoint already filters suspended and draft rows.
          .where((academy) =>
              (academy['id']?.toString().isNotEmpty ?? false) &&
              !linked.contains(academy['id'].toString()))
          .toList();
      if (!mounted) return;
      if (options.isEmpty) {
        await _showMessage('لا توجد أكاديميات نشطة متاحة للربط حالياً.');
        return;
      }

      final search = TextEditingController();
      final selectedId = await showDialog<String>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            final query = search.text.trim().toLowerCase();
            final filtered = options.where((academy) {
              final name = _name(academy['displayName'], academy['id'].toString());
              return name.toLowerCase().contains(query) ||
                  academy['id'].toString().toLowerCase().contains(query);
            }).toList();
            return AlertDialog(
              title: const Text('اختيار أكاديمية للربط'),
              content: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: search,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'ابحث باسم الأكاديمية أو معرّفها',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 320,
                      child: filtered.isEmpty
                          ? const Center(child: Text('لا توجد نتائج مطابقة.'))
                          : ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (context, index) {
                                final academy = filtered[index];
                                final id = academy['id'].toString();
                                return ListTile(
                                  leading: const Icon(Icons.school_outlined),
                                  title: Text(_name(academy['displayName'], id)),
                                  subtitle: Text('$id • ${academy['stage']}'),
                                  onTap: () => Navigator.pop(dialogContext, id),
                                );
                              },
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
              ],
            );
          },
        ),
      );
      search.dispose();
      if (selectedId == null || selectedId.isEmpty) return;
      await _send('PUT', 'academies/${Uri.encodeComponent(selectedId)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم ربط الأكاديمية بالمؤسسة.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  Future<void> _unlinkAcademy(Map<String, dynamic> academy) async {
    final academyId = academy['academyId']?.toString() ?? '';
    if (academyId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('فك ارتباط الأكاديمية'),
        content: Text('هل تريد فك ارتباط الأكاديمية $academyId؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('فك الارتباط')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _send('DELETE', 'academies/${Uri.encodeComponent(academyId)}');
      if (mounted) setState(() => _academies = _loadCollection('academies'));
      await _showMessage('تم فك ارتباط الأكاديمية.');
    } catch (error) {
      await _showMessage(error.toString().replaceFirst('Exception: ', ''), error: true);
    }
  }

  String _name(dynamic value, String fallback) {
    if (value is Map) {
      final name = (value['ar'] ?? value['en'] ?? '').toString().trim();
      if (name.isNotEmpty) return name;
    }
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return fallback;
  }

  Widget _section({
    required String title,
    required Future<List<Map<String, dynamic>>> future,
    required Widget Function(Map<String, dynamic>) itemBuilder,
    Widget? action,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                if (action != null) action,
              ],
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return Text(
                    snapshot.error.toString().replaceFirst('Exception: ', ''),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  );
                }
                final items = snapshot.data ?? [];
                if (items.isEmpty) return const Text('لا توجد سجلات حالياً.');
                return Column(children: items.map(itemBuilder).toList());
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.institutionName),
          actions: [
            IconButton(
              tooltip: 'تحديث البيانات',
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(_reload),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance, size: 36),
                title: Text(widget.institutionName),
                subtitle: Text('الصلاحية: ${widget.role}'),
              ),
            ),
            _section(
              title: 'أعضاء المؤسسة',
              future: _members,
              action: _canManageMembers
                  ? IconButton(
                      tooltip: 'دعوة عضو',
                      onPressed: _addMember,
                      icon: const Icon(Icons.person_add_alt_1),
                    )
                  : null,
              itemBuilder: (member) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(member['email']?.toString() ?? '—'),
                subtitle: Text('${member['role']} • ${member['status']}'),
                trailing: Wrap(
                  spacing: 0,
                  children: [
                    if (widget.role == 'institution_owner' &&
                        member['role'] != 'institution_owner' &&
                        member['status'] == 'active')
                      IconButton(
                        tooltip: 'نقل الملكية إلى هذا العضو',
                        icon: const Icon(Icons.workspace_premium_outlined),
                        onPressed: () => _transferOwnership(member),
                      ),
                    if (_canManageMembers && member['role'] != 'institution_owner')
                      IconButton(
                        tooltip: 'سحب العضوية',
                        icon: const Icon(Icons.person_remove_alt_1),
                        onPressed: () => _revokeMember(member),
                      ),
                  ],
                ),
              ),
            ),
            _section(
              title: 'الأكاديميات التابعة',
              future: _academies,
              action: _canManageAcademies
                  ? IconButton(
                      tooltip: 'ربط أكاديمية',
                      onPressed: _linkAcademy,
                      icon: const Icon(Icons.add_link),
                    )
                  : null,
              itemBuilder: (academy) {
                final id = academy['academyId']?.toString() ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.school_outlined),
                  title: Text(_name(academy['displayName'], id)),
                  subtitle: Text('$id • ${academy['stage']} • ${academy['status']}'),
                  trailing: _canManageAcademies
                      ? IconButton(
                          tooltip: 'فك ارتباط الأكاديمية',
                          icon: const Icon(Icons.link_off),
                          onPressed: () => _unlinkAcademy(academy),
                        )
                      : null,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
