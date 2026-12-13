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
    super.key,
  });

  final String academyId;
  final String courseId;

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

  Future<List<Map<String, dynamic>>> _load() async {
    final token = await _auth.ensureAccessToken();
    if (token == null) throw Exception('سجّل الدخول.');
    final paths = [
      '$apiBaseUrl/api/v1/instructor/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/enrollments',
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/courses/${Uri.encodeComponent(widget.courseId)}/enrollments',
    ];
    for (final p in paths) {
      final r = await http.get(
        Uri.parse(p),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (r.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة.');
      }
      if (r.statusCode == 200) {
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        final list = d is List ? d : (d is Map ? d['enrollments'] as List? ?? const [] : const []);
        return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('تقدم الطلاب — ${widget.courseId}'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => _future = _load()),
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
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                    FilledButton(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                        );
                        setState(() => _future = _load());
                      },
                      child: const Text('تسجيل الدخول'),
                    ),
                  ],
                ),
              );
            }
            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return const Center(child: Text('لا يوجد طلاب مسجلون أو الواجهة غير متاحة.'));
            }
            return ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final e = list[i];
                final progress = (e['averageProgressPercent'] as num?)?.toDouble() ??
                    (e['progressPercent'] as num?)?.toDouble() ??
                    0;
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(child: Text('${progress.round()}%')),
                    title: Text(e['studentEmail']?.toString() ??
                        e['userId']?.toString() ??
                        e['enrollmentId']?.toString() ??
                        '—'),
                    subtitle: Text('الحالة: ${e['status'] ?? '—'}'),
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
