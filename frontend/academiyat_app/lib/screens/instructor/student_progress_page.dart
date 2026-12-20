import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';

class StudentProgressPage extends StatefulWidget {
  const StudentProgressPage({
    required this.academyId,
    required this.courseId,
    this.courseTitle,
    this.academyAdminAccess = false,
    this.loadLearners,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String? courseTitle;

  /// Academy administrators must use the academy-scoped admin endpoint;
  /// instructor assignments use the instructor-scoped endpoint.
  final bool academyAdminAccess;

  /// Optional data source for deterministic widget tests and embedded previews.
  final Future<List<Map<String, dynamic>>> Function()? loadLearners;

  @override
  State<StudentProgressPage> createState() => _StudentProgressPageState();
}

class _StudentProgressPageState extends State<StudentProgressPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void didUpdateWidget(covariant StudentProgressPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.academyId != widget.academyId ||
        oldWidget.courseId != widget.courseId ||
        oldWidget.academyAdminAccess != widget.academyAdminAccess) {
      // A parent may reuse this page for another course. Never keep showing
      // the previous course's learner data under the new course identity.
      _future = _load();
    }
  }

  Future<List<Map<String, dynamic>>> _load() {
    return widget.loadLearners?.call() ?? _loadFromApi();
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول.');

    // Keep role-specific endpoints aligned with the server authorization:
    // academy admins can inspect all academy-course learners, while instructors
    // can inspect only courses assigned to them.
    final endpoint = widget.academyAdminAccess
        ? '/api/v1/admin/academies'
        : '/api/v1/instructor/academies';
    final uri = Uri.parse(
      '$apiBaseUrl$endpoint/${Uri.encodeComponent(widget.academyId)}'
      '/courses/${Uri.encodeComponent(widget.courseId)}/learners',
    );
    final response = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) {
      throw Exception(widget.academyAdminAccess
          ? 'لا تملك صلاحية عرض طلاب هذه الأكاديمية.'
          : 'لا تملك صلاحية عرض تقدم هذه الدورة. يجب أن تكون مدرّساً معيّناً عليها.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل تقدم الطلاب (HTTP ${response.statusCode}).');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final list = decoded is List
        ? decoded
        : (decoded is Map ? decoded['learners'] as List? ?? const [] : const []);
    return list
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  double? _numberValue(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  Widget _metric(IconData icon, String label, String value) {
    return SizedBox(
      width: 135,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                Text(value, style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(String? status) {
    final label = switch (status) {
      'active' => 'نشط',
      'completed' => 'مكتمل',
      'cancelled' => 'ملغى',
      'pending' => 'قيد الانتظار',
      _ => status?.isNotEmpty == true ? status! : 'غير محدد',
    };
    return Chip(
      visualDensity: VisualDensity.compact,
      label: Text(label),
    );
  }

  String _formatDate(DateTime? value) {
    if (value == null) return '—';
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    return '$day/$month/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.courseTitle?.trim().isNotEmpty == true
                ? 'تقدم الطلاب — ${widget.courseTitle}'
                : 'تقدم الطلاب — ${widget.courseId}',
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() {
                  _future = _load();
                });
              },
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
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
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(message, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                setState(() {
                  _future = _load();
                });
              },
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                            if (requiresAuthentication)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => const AuthPage(),
                                    ),
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _future = _load();
                                    });
                                  }
                                },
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
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.groups_outlined,
                        size: 48,
                        color: Theme.of(context).colorScheme.secondary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'لا يوجد طلاب مسجلون في هذه الدورة حتى الآن.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'ستظهر بيانات التقدم هنا بعد تسجيل أول طالب في الدورة.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () {
                setState(() {
                  _future = _load();
                });
              },
                        icon: const Icon(Icons.refresh),
                        label: const Text('تحديث القائمة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final e = list[i];
                // Be tolerant of numeric strings from older/imported API data.
                // A malformed optional metric must not crash the entire learner list.
                final progress = (_numberValue(e['averageProgressPercent']) ??
                        _numberValue(e['progressPercent']) ??
                        0)
                    .clamp(0.0, 100.0)
                    .toDouble();
                final completed = (_numberValue(e['completedLessons']) ?? 0).toInt();
                final tracked = (_numberValue(e['trackedLessons']) ?? 0).toInt();
                final attempts = (_numberValue(e['assessmentAttempts']) ?? 0).toInt();
                final score = _numberValue(e['averageAssessmentScore']);
                final lastActivity = DateTime.tryParse(
                  e['lastActivityAt']?.toString() ?? '',
                );
                final enrolledAt = DateTime.tryParse(
                  e['enrolledAt']?.toString() ?? '',
                );
                final hasCertificate = e['hasIssuedCertificate'] == true;
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              child: Text('${progress.round()}%'),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                e['email']?.toString() ??
                                    e['studentId']?.toString() ??
                                    e['userId']?.toString() ??
                                    e['enrollmentId']?.toString() ??
                                    'طالب',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            _statusChip(e['enrollmentStatus']?.toString()),
                          ],
                        ),
                        const SizedBox(height: 14),
                        LinearProgressIndicator(value: progress / 100),
                        const SizedBox(height: 8),
                        Text('إنجاز الدروس: $completed من $tracked'),
                        const Divider(height: 24),
                        Wrap(
                          spacing: 18,
                          runSpacing: 12,
                          children: [
                            _metric(
                              Icons.quiz_outlined,
                              'محاولات الاختبارات',
                              '$attempts',
                            ),
                            _metric(
                              Icons.grade_outlined,
                              'متوسط العلامة',
                              score == null ? '—' : '${score.toStringAsFixed(1)}%',
                            ),
                            _metric(
                              Icons.workspace_premium_outlined,
                              'الشهادة',
                              hasCertificate ? 'صادرة' : 'غير صادرة',
                            ),
                          ],
                        ),
                        if (enrolledAt != null || lastActivity != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            'التسجيل: ${_formatDate(enrolledAt)}  •  آخر نشاط: ${_formatDate(lastActivity)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
