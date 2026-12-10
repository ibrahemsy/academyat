import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const _learningTokenStorage = FlutterSecureStorage();

class MyCoursesPage extends StatefulWidget {
  const MyCoursesPage({
    required this.apiBaseUrl,
    required this.onOpenCourse,
    super.key,
  });

  final String apiBaseUrl;
  final void Function(String academyId, String courseId, String enrollmentId) onOpenCourse;

  @override
  State<MyCoursesPage> createState() => _MyCoursesPageState();
}

class _MyCoursesPageState extends State<MyCoursesPage> {
  late Future<List<Map<String, dynamic>>> _enrollments;
  String _filter = 'all';
  String _query = '';
  String _sort = 'recent';

  @override
  void initState() {
    super.initState();
    _enrollments = _loadEnrollments();
  }

  Future<List<Map<String, dynamic>>> _loadEnrollments() async {
    final token = await _learningTokenStorage.read(key: 'access_token');
    if (token == null) throw Exception('يرجى تسجيل الدخول لعرض دوراتك.');
    final response = await http.get(
      Uri.parse('${widget.apiBaseUrl}/api/v1/learning/enrollments'),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      final code = decoded is Map ? decoded['code']?.toString() : null;
      throw Exception(code ?? 'تعذر تحميل الدورات (HTTP ${response.statusCode})');
    }
    if (decoded is! List) throw const FormatException('استجابة التسجيلات غير صحيحة.');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  void _refresh() => setState(() => _enrollments = _loadEnrollments());

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('دوراتي التعليمية'),
          actions: [
            IconButton(onPressed: _refresh, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
          ],
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _enrollments,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.school_outlined, size: 48),
                  const SizedBox(height: 12),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
                ]),
              ));
            }
            final all = snapshot.data ?? const <Map<String, dynamic>>[];
            final items = all.where((item) {
              final status = item['status']?.toString() ?? '';
              if (_filter == 'active' && status != 'active') return false;
              if (_filter == 'completed' && status != 'completed') return false;
              final query = _query.trim().toLowerCase();
              if (query.isEmpty) return true;
              final courseId = item['courseId']?.toString().toLowerCase() ?? '';
              final academyId = item['academyId']?.toString().toLowerCase() ?? '';
              final courseTitle = (item['courseTitle'] ?? item['title'] ?? '').toString().toLowerCase();
              final academyTitle = (item['academyTitle'] ?? '').toString().toLowerCase();
              return courseId.contains(query) || academyId.contains(query) ||
                  courseTitle.contains(query) || academyTitle.contains(query);
            }).toList()
              ..sort((a, b) {
                if (_sort == 'progress') {
                  final aProgress = (a['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                  final bProgress = (b['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                  return bProgress.compareTo(aProgress);
                }
                final aDate = DateTime.tryParse(a['enrolledAt']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
                final bDate = DateTime.tryParse(b['enrolledAt']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
                return bDate.compareTo(aDate);
              });
            final completed = all.where((item) => item['status'] == 'completed').length;
            final active = all.where((item) => item['status'] == 'active').length;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(children: [
                    Expanded(child: _SummaryValue(label: 'إجمالي التسجيلات', value: all.length.toString(), icon: Icons.library_books_outlined)),
                    Expanded(child: _SummaryValue(label: 'قيد الدراسة', value: active.toString(), icon: Icons.play_circle_outline)),
                    Expanded(child: _SummaryValue(label: 'مكتملة', value: completed.toString(), icon: Icons.task_alt)),
                  ]),
                )),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'ابحث ضمن دوراتي',
                    hintText: 'اسم/رمز الدورة أو الأكاديمية',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty ? null : IconButton(
                      tooltip: 'مسح البحث',
                      onPressed: () => setState(() => _query = ''),
                      icon: const Icon(Icons.clear),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'all', label: Text('الكل')),
                    ButtonSegment(value: 'active', label: Text('قيد الدراسة')),
                    ButtonSegment(value: 'completed', label: Text('مكتملة')),
                  ],
                  selected: {_filter},
                  onSelectionChanged: (value) => setState(() => _filter = value.first),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _sort,
                  decoration: const InputDecoration(
                    labelText: 'ترتيب الدورات',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.sort),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'recent', child: Text('الأحدث تسجيلاً')),
                    DropdownMenuItem(value: 'progress', child: Text('الأعلى تقدماً')),
                  ],
                  onChanged: (value) => setState(() => _sort = value ?? 'recent'),
                ),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  Card(child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(children: [
                      const Icon(Icons.menu_book_outlined, size: 44),
                      const SizedBox(height: 12),
                      Text(all.isEmpty ? 'لم تسجل في أي دورة بعد.' : 'لا توجد دورات ضمن هذا التصنيف.'),
                      const SizedBox(height: 8),
                      Text(all.isNotEmpty && _query.trim().isNotEmpty
                          ? 'لا توجد نتائج تطابق البحث الحالي. جرّب كلمة أخرى أو غيّر التصنيف.'
                          : all.isEmpty
                              ? 'يمكنك استعراض فهرس الأكاديميات واختيار دورة مناسبة.'
                              : 'جرّب تغيير التصنيف أو تحديث قائمة الدورات.', textAlign: TextAlign.center),
                    ]),
                  ))
                else
                  ...items.map((item) {
                    final status = item['status']?.toString() ?? 'unknown';
                    final progress = (item['averageProgressPercent'] as num?)?.toDouble() ?? 0;
                    final tracked = item['trackedLessons'] ?? 0;
                    final completedLessons = item['completedLessons'] ?? 0;
                    final academyId = item['academyId']?.toString() ?? '';
                    final courseId = item['courseId']?.toString() ?? '';
                    final courseTitle = (item['courseTitle'] ?? item['title'] ?? courseId).toString();
                    final academyTitle = (item['academyTitle'] ?? academyId).toString();
                    final enrollmentId = item['enrollmentId']?.toString() ?? '';
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const CircleAvatar(child: Icon(Icons.menu_book_outlined)),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(courseTitle, style: Theme.of(context).textTheme.titleMedium),
                              Text('رمز الدورة: $courseId', style: Theme.of(context).textTheme.bodySmall),
                              Text('الأكاديمية: $academyTitle', style: Theme.of(context).textTheme.bodySmall),
                            ])),
                            Chip(label: Text(status == 'completed' ? 'مكتملة' : status == 'active' ? 'قيد الدراسة' : status)),
                          ]),
                          const SizedBox(height: 14),
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            const Text('متوسط التقدم'),
                            Text('${progress.toStringAsFixed(1)}%'),
                          ]),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: (progress / 100).clamp(0, 1)),
                          const SizedBox(height: 8),
                          Text('الدروس المكتملة: $completedLessons من $tracked درساً متابعاً'),
                          if (item['enrolledAt'] != null)
                            Text('تاريخ التسجيل: ${_formatDate(item['enrolledAt'])}', style: Theme.of(context).textTheme.bodySmall),
                          if (item['lastActivityAt'] != null)
                            Text('آخر نشاط تعليمي: ${_formatDate(item['lastActivityAt'])}', style: Theme.of(context).textTheme.bodySmall),
                          const SizedBox(height: 12),
                          SizedBox(width: double.infinity, child: FilledButton.icon(
                            onPressed: academyId.isEmpty || courseId.isEmpty || enrollmentId.isEmpty ? null : () => widget.onOpenCourse(academyId, courseId, enrollmentId),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('متابعة التعلم'),
                          )),
                        ]),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _formatDate(dynamic value) {
  final parsed = DateTime.tryParse(value?.toString() ?? '');
  if (parsed == null) return 'غير متاح';
  final local = parsed.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year} - $hour:$minute';
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Column(children: [
    Icon(icon, size: 24),
    const SizedBox(height: 6),
    Text(value, style: Theme.of(context).textTheme.titleLarge),
    Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
  ]);
}
