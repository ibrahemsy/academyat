import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class AcademyLearnersPage extends StatefulWidget {
  const AcademyLearnersPage({required this.academyId, this.loadCourses, this.loadLearners, super.key});
  final String academyId;
  final Future<List<Map<String, dynamic>>> Function()? loadCourses;
  final Future<List<Map<String, dynamic>>> Function(String courseId)? loadLearners;
  @override
  State<AcademyLearnersPage> createState() => _AcademyLearnersPageState();
}

class _AcademyLearnersPageState extends State<AcademyLearnersPage> {
  final _auth = AuthService();
  bool _loadingCourses = true;
  bool _loadingLearners = false;
  String? _error;
  String? _selectedCourseId;
  List<Map<String, dynamic>> _courses = [];
  List<Map<String, dynamic>> _learners = [];
  int _learnersRequestGeneration = 0;
  final _learnerSearchController = TextEditingController();
  String _enrollmentFilter = 'all';

  @override
  void initState() { super.initState(); _loadCourses(); }

  @override
  void dispose() {
    _learnerSearchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _visibleLearners {
    final query = _learnerSearchController.text.trim().toLowerCase();
    return _learners.where((learner) {
      final email = (learner['email'] ?? '').toString().toLowerCase();
      final id = (learner['userId'] ?? learner['studentId'] ?? '').toString().toLowerCase();
      final matchesQuery = query.isEmpty || email.contains(query) || id.contains(query);
      final status = learner['enrollmentStatus']?.toString() ?? '';
      final matchesStatus = _enrollmentFilter == 'all' || status == _enrollmentFilter;
      return matchesQuery && matchesStatus;
    }).toList();
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  String _courseTitle(Map<String, dynamic> course) {
    final title = course['title'];
    if (title is Map) return (title['ar'] ?? title['en'] ?? course['id'] ?? '—').toString();
    return (title ?? course['id'] ?? '—').toString();
  }

  Future<void> _loadCourses() async {
    setState(() { _loadingCourses = true; _error = null; });
    try {
      if (widget.loadCourses != null) {
        final courses = await widget.loadCourses!();
        if (!mounted) return;
        setState(() {
          _courses = courses;
          _selectedCourseId = courses.isEmpty ? null : courses.first['id']?.toString();
          _loadingCourses = false;
        });
        if (_selectedCourseId != null) await _loadLearners();
        return;
      }
      final token = await _token();
      final uri = Uri.parse('$apiBaseUrl/api/v1/academies/' +
          Uri.encodeComponent(widget.academyId) + '/admin/catalog/courses');
      final response = await http.get(uri, headers: {'Authorization': 'Bearer ' + token})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
      if (response.statusCode == 403) throw Exception('لا تملك صلاحية إدارة هذه الأكاديمية.');
      if (response.statusCode != 200) throw Exception('تعذر تحميل البرامج (HTTP ' + response.statusCode.toString() + ').');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['courses'] is! List) {
        throw const FormatException('صيغة فهرس الدورات غير صحيحة.');
      }
      final courses = (decoded['courses'] as List).whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList();
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _selectedCourseId = courses.isEmpty ? null : courses.first['id']?.toString();
        _loadingCourses = false;
      });
      if (_selectedCourseId != null) await _loadLearners();
    } catch (e) {
      if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loadingCourses = false; });
    }
  }

  Future<void> _loadLearners() async {
    final courseId = _selectedCourseId;
    if (courseId == null || courseId.isEmpty) return;
    final requestGeneration = ++_learnersRequestGeneration;
    setState(() { _loadingLearners = true; _error = null; });
    try {
      if (widget.loadLearners != null) {
        final learners = await widget.loadLearners!(courseId);
        if (!mounted || requestGeneration != _learnersRequestGeneration) return;
        setState(() { _learners = learners; _loadingLearners = false; });
        return;
      }
      final token = await _token();
      final uri = Uri.parse('$apiBaseUrl/api/v1/admin/academies/' +
          Uri.encodeComponent(widget.academyId) + '/courses/' +
          Uri.encodeComponent(courseId) + '/learners');
      final response = await http.get(uri, headers: {'Authorization': 'Bearer ' + token})
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) { await _auth.clearToken(); throw Exception('انتهت الجلسة.'); }
      if (response.statusCode == 403) throw Exception('لا تملك صلاحية عرض تقدم الطلاب.');
      if (response.statusCode != 200) throw Exception('تعذر تحميل الطلاب (HTTP ' + response.statusCode.toString() + ').');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) throw const FormatException('صيغة قائمة الطلاب غير صحيحة.');
      if (!mounted || requestGeneration != _learnersRequestGeneration) return;
      setState(() {
        _learners = decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _loadingLearners = false;
      });
    } catch (e) {
      if (mounted && requestGeneration == _learnersRequestGeneration) {
        setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loadingLearners = false; });
      }
    }
  }

  num? _numberValue(dynamic value) {
    final parsed = value is num
        ? value
        : value is String
            ? num.tryParse(value.trim())
            : null;
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '—';
    return parsed.year.toString().padLeft(4, '0') + '-' +
        parsed.month.toString().padLeft(2, '0') + '-' +
        parsed.day.toString().padLeft(2, '0');
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('طلاب الأكاديمية وتقدمهم'), actions: [
          IconButton(tooltip: 'تحديث', onPressed: _loadingCourses || _loadingLearners ? null : () {
            if (_selectedCourseId == null) { _loadCourses(); } else { _loadLearners(); }
          }, icon: const Icon(Icons.refresh)),
        ]),
        body: _loadingCourses
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _courses.isEmpty
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _loadCourses, child: const Text('إعادة المحاولة')),
                  ])))
                : ListView(padding: const EdgeInsets.all(16), children: [
                    const Text('اختر الدورة لعرض الطلاب المسجلين ومتابعة تقدمهم ونتائج تقييماتهم.'),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _selectedCourseId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الدورة', border: OutlineInputBorder()),
                      items: _courses.map((course) => DropdownMenuItem<String>(
                        value: course['id']?.toString(),
                        child: Text(_courseTitle(course), overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: _loadingLearners ? null : (value) {
                        if (value == null || value == _selectedCourseId) return;
                        // Search and status filters belong to the selected course.
                        // Clear them when switching courses so a previous filter
                        // cannot make the next course appear to have no learners.
                        _learnerSearchController.clear();
                        setState(() {
                          _selectedCourseId = value;
                          _learners = [];
                          _enrollmentFilter = 'all';
                        });
                        _loadLearners();
                      },
                    ),
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                    if (_loadingLearners) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                    if (!_loadingLearners && _selectedCourseId != null) ...[
                      const SizedBox(height: 16),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _metric(context, 'الطلاب', _learners.length.toString(), Icons.groups_outlined),
                        _metric(context, 'أكملوا الدورة', _learners.where((e) => e['enrollmentStatus'] == 'completed').length.toString(), Icons.task_alt),
                        _metric(context, 'حصلوا على شهادة', _learners.where((e) => e['hasIssuedCertificate'] == true).length.toString(), Icons.workspace_premium_outlined),
                      ]),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _learnerSearchController,
                        decoration: InputDecoration(
                          labelText: 'البحث بالبريد الإلكتروني أو رقم الطالب',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _learnerSearchController.text.isEmpty ? null : IconButton(
                            tooltip: 'مسح البحث',
                            onPressed: () {
                              _learnerSearchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.clear),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _enrollmentFilter,
                        decoration: const InputDecoration(labelText: 'حالة التسجيل', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'all', child: Text('جميع الحالات')),
                          DropdownMenuItem(value: 'active', child: Text('نشط')),
                          DropdownMenuItem(value: 'completed', child: Text('مكتمل')),
                        ],
                        onChanged: (value) => setState(() => _enrollmentFilter = value ?? 'all'),
                      ),
                      const SizedBox(height: 8),
                      Text('النتائج المعروضة: ${_visibleLearners.length} من ${_learners.length}'),
                      if (_learners.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('لا يوجد طلاب مسجلون في هذه الدورة حالياً.'))),
                      if (_learners.isNotEmpty && _visibleLearners.isEmpty)
                        const Card(child: Padding(padding: EdgeInsets.all(20), child: Text('لا توجد نتائج مطابقة للبحث أو حالة التسجيل.'))),
                      for (final learner in _visibleLearners)
                        Card(child: ExpansionTile(
                          leading: CircleAvatar(child: Text((_numberValue(learner['averageProgressPercent']) ?? 0).round().clamp(0, 100).toString() + '%')),
                          title: Text((learner['email'] ?? learner['studentId'] ?? 'طالب').toString()),
                          subtitle: Text('الدروس: ' + (learner['completedLessons'] ?? 0).toString() + '/' +
                              (learner['trackedLessons'] ?? 0).toString() + ' • ' +
                              ((learner['enrollmentStatus'] == 'completed') ? 'مكتمل' :
                               (learner['enrollmentStatus'] == 'active') ? 'نشط' : '—')),
                          children: [
                            ListTile(title: const Text('تاريخ التسجيل'), trailing: Text(_date(learner['enrolledAt']))),
                            ListTile(title: const Text('آخر نشاط'), trailing: Text(_date(learner['lastActivityAt']))),
                            ListTile(title: const Text('محاولات الاختبارات'), trailing: Text((learner['assessmentAttempts'] ?? 0).toString())),
                            ListTile(title: const Text('متوسط نتائج الاختبارات'), trailing: Text(_numberValue(learner['averageAssessmentScore'])?.toString() == null ? '—' : _numberValue(learner['averageAssessmentScore']).toString() + '%')),
                            ListTile(title: const Text('الشهادة'), trailing: Text(learner['hasIssuedCertificate'] == true ? 'صادرة' : 'غير صادرة')),
                          ],
                        )),
                    ],
                    const SizedBox(height: 8),
                    Text('الأكاديمية: ' + widget.academyId, style: Theme.of(context).textTheme.bodySmall),
                  ]),
      ),
    );
  }

  Widget _metric(BuildContext context, String title, String value, IconData icon) {
    return SizedBox(width: 150, child: Card(child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20),
        const SizedBox(height: 8),
        Text(value, style: Theme.of(context).textTheme.titleLarge),
        Text(title, style: Theme.of(context).textTheme.bodySmall),
      ]),
    )));
  }
}
