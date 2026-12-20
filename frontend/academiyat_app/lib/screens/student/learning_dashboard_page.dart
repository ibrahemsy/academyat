import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../../services/catalogue_service.dart';
import '../auth/auth_page.dart';
import '../auth/accept_academy_invitation_page.dart';
import '../catalogue/course_detail_page.dart';
import 'wallet_page.dart';

typedef StudentRecordsLoader = Future<List<Map<String, dynamic>>> Function();

class StudentLearningPage extends StatefulWidget {
  const StudentLearningPage({this.loadEnrollments, this.loadCertificates, super.key});

  final StudentRecordsLoader? loadEnrollments;
  final StudentRecordsLoader? loadCertificates;

  @override
  State<StudentLearningPage> createState() => _StudentLearningPageState();
}

class _StudentLearningPageState extends State<StudentLearningPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _enrollments;
  late Future<List<Map<String, dynamic>>> _certificates;
  Map<String, String> _courseTitles = {};
  Map<String, Map<String, dynamic>> _courseDetails = {};
  bool _refreshing = false;
  String? _catalogueNotice;

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
    _certificates = _loadCertificates();
  }

  List<Map<String, dynamic>> _parseObjectList(
    dynamic decoded, {
    required String label,
    required List<String> requiredFields,
  }) {
    if (decoded is! List) {
      throw FormatException('صيغة قائمة $label غير صحيحة.');
    }
    final records = <Map<String, dynamic>>[];
    for (var index = 0; index < decoded.length; index++) {
      final value = decoded[index];
      if (value is! Map) {
        throw FormatException('السجل رقم ${index + 1} في $label غير صالح.');
      }
      final record = Map<String, dynamic>.from(value);
      for (final field in requiredFields) {
        final fieldValue = record[field]?.toString().trim() ?? '';
        if (fieldValue.isEmpty) {
          throw FormatException(
            'السجل رقم ${index + 1} في $label لا يحتوي على الحقل المطلوب: $field.',
          );
        }
      }
      records.add(record);
    }
    return records;
  }

  Future<List<Map<String, dynamic>>> _loadCertificates() async {
    final injectedLoader = widget.loadCertificates;
    if (injectedLoader != null) return injectedLoader();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/certificates'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الشهادات (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return _parseObjectList(
      decoded,
      label: 'الشهادات',
      requiredFields: const ['certificateNumber', 'academyId', 'courseId', 'status'],
    );
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final injectedLoader = widget.loadEnrollments;
    if (injectedLoader != null) return injectedLoader();
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل دوراتك (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final enrollments = _parseObjectList(
      decoded,
      label: 'الدورات المسجل بها',
      requiredFields: const ['enrollmentId', 'academyId', 'courseId', 'status'],
    );
    try {
      final catalogue = await CatalogueService().load();
      final titles = <String, String>{};
      final details = <String, Map<String, dynamic>>{};
      for (final course in catalogue.courses) {
        final key = '${course['academyId']}:${course['id']}';
        final t = course['title'];
        titles[key] = t is Map ? (t['ar'] ?? t['en'] ?? course['id']).toString() : (t ?? course['id']).toString();
        details[key] = Map<String, dynamic>.from(course);
      }
      if (mounted) {
        setState(() {
          _courseTitles = titles;
          _courseDetails = details;
          _catalogueNotice = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _catalogueNotice =
              'تعذر تحديث أسماء الدورات وتفاصيلها؛ ستبقى سجلات التسجيل متاحة باستخدام معرف الدورة.';
        });
      }
    }
    return enrollments;
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _enrollments = _loadEnrollments();
      _certificates = _loadCertificates();
    });
    try {
      await Future.wait([_enrollments, _certificates]);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  String _enrollmentStatusLabel(String status) {
    switch (status) {
      case 'active':
        return 'نشط';
      case 'completed':
        return 'مكتمل';
      case 'pending_payment':
        return 'بانتظار الدفع';
      case 'pending_manual_review':
        return 'بانتظار مراجعة الدفع';
      case 'cancelled':
        return 'ملغى';
      case 'suspended':
        return 'موقوف';
      case 'refunded':
        return 'مسترد';
      default:
        return 'غير معروف';
    }
  }

  String _certificateStatusLabel(String status) {
    switch (status) {
      case 'issued':
        return 'صادرة وصالحة';
      case 'revoked':
        return 'ملغاة';
      default:
        return 'حالة غير معروفة';
    }
  }

  String _certificateCourseTitle(Map<String, dynamic> certificate) {
    final academyId = certificate['academyId']?.toString() ?? '';
    final courseId = certificate['courseId']?.toString() ?? '';
    return _courseTitles['$academyId:$courseId'] ?? courseId;
  }

  String? _certificateIssuedDate(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return null;
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day/$month/${date.year}';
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
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح صفحة الشهادة.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('لوحة التعلم'),
          actions: [
            IconButton(
              tooltip: 'محفظتي',
              icon: const Icon(Icons.account_balance_wallet_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const StudentWalletPage(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'قبول دعوة أكاديمية',
              icon: const Icon(Icons.mail_outline),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const AcceptAcademyInvitationPage(),
              )),
            ),
            IconButton(
              icon: _refreshing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh),
              onPressed: _refreshing ? null : _refresh,
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('دوراتي', style: Theme.of(context).textTheme.titleLarge),
              if (_catalogueNotice != null) ...[
                const SizedBox(height: 8),
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_catalogueNotice!)),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: _enrollments,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    final msg = snapshot.error.toString();
                    if (msg.contains('انتهت جلسة')) {
                      return Column(
                        children: [
                          Text(msg.replaceFirst('Exception: ', '')),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                              );
                              _refresh();
                            },
                            child: const Text('تسجيل الدخول'),
                          ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(msg.replaceFirst('Exception: ', '')),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _refreshing
                              ? null
                              : () {
                                  setState(() {
                                    _enrollments = _loadEnrollments();
                                  });
                                },
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة تحميل الدورات'),
                        ),
                      ],
                    );
                  }
                  final list = snapshot.data ?? [];
                  if (list.isEmpty) {
                    return const Text('لم تسجّل في أي دورة بعد.');
                  }
                  return Column(
                    children: list.map((e) {
                      final academyId = e['academyId']?.toString() ?? '';
                      final courseId = e['courseId']?.toString() ?? '';
                      final key = '$academyId:$courseId';
                      final title = _courseTitles[key] ?? courseId;
                      final rawProgress = e['averageProgressPercent'];
                      final progress = rawProgress is num &&
                              rawProgress.isFinite &&
                              rawProgress >= 0 &&
                              rawProgress <= 100
                          ? rawProgress.toDouble()
                          : 0.0;
                      final status = e['status']?.toString() ?? '';
                      final canOpenCourse = status == 'active' || status == 'completed';
                      return Card(
                        child: ListTile(
                          title: Text(title),
                          subtitle: Text(
                            'التقدم: ${progress.toStringAsFixed(0)}% — الحالة: ${_enrollmentStatusLabel(status)}',
                          ),
                          trailing: Icon(
                            canOpenCourse ? Icons.chevron_left : Icons.lock_outline,
                            color: canOpenCourse ? null : Theme.of(context).disabledColor,
                          ),
                          enabled: canOpenCourse,
                          onTap: canOpenCourse
                              ? () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => CourseDetailPage(
                                        academyId: academyId,
                                        courseId: courseId,
                                        initialEnrollmentId: e['enrollmentId']?.toString(),
                                        courseSummary: _courseDetails[key] ?? {
                                          'id': courseId,
                                          'academyId': academyId,
                                          'title': title,
                                        },
                                      ),
                                    ),
                                  );
                                }
                              : null,
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 24),
              Text('شهاداتي', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: _certificates,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            setState(() {
                              _certificates = _loadCertificates();
                            });
                          },
                          icon: const Icon(Icons.refresh),
                          label: const Text('إعادة تحميل الشهادات'),
                        ),
                      ],
                    );
                  }
                  final list = snapshot.data ?? [];
                  if (list.isEmpty) return const Text('لا توجد شهادات صادرة بعد.');
                  return Column(
                    children: list.map((c) {
                      final number = c['certificateNumber']?.toString() ?? '—';
                      final status = c['status']?.toString() ?? '';
                      final courseTitle = _certificateCourseTitle(c);
                      final issuedDate = _certificateIssuedDate(c['issuedAt']);
                      final lessonCount = c['lessonCount'];
                      final certificateDetails = <String>[
                        'رقم: $number',
                        _certificateStatusLabel(status),
                        if (issuedDate != null) 'تاريخ الإصدار: $issuedDate',
                        if (lessonCount is int && lessonCount > 0)
                          'عدد الدروس: $lessonCount',
                      ].join(' — ');
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            status == 'issued' ? Icons.verified : Icons.block,
                            color: status == 'issued' ? Colors.green : Theme.of(context).colorScheme.error,
                          ),
                          title: Text(courseTitle),
                          subtitle: Text(certificateDetails),
                          trailing: status == 'issued'
                              ? IconButton(
                                  icon: const Icon(Icons.open_in_new),
                                  onPressed: () => _openCertificate(c),
                                )
                              : null,
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
