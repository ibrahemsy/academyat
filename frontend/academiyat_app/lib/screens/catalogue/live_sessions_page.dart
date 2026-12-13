import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class LiveSessionsPage extends StatefulWidget {
  const LiveSessionsPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.enrollmentId,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final String? enrollmentId;

  @override
  State<LiveSessionsPage> createState() => _LiveSessionsPageState();
}

class _LiveSessionsPageState extends State<LiveSessionsPage> {
  final _auth = AuthService();
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final token = await _auth.readToken();
    final headers = <String, String>{};
    if (token != null) headers['Authorization'] = 'Bearer $token';

    if (widget.enrollmentId != null && token != null) {
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(widget.enrollmentId!)}'
        '/academies/${Uri.encodeComponent(widget.academyId)}'
        '/courses/${Uri.encodeComponent(widget.courseId)}'
        '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
      );
      final r = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        if (d is List) {
          return d.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
    }

    final adminUri = Uri.parse(
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}'
      '/courses/${Uri.encodeComponent(widget.courseId)}'
      '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
    );
    if (token != null) {
      final r = await http.get(adminUri, headers: headers).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        final list = d is List ? d : (d is Map ? d['sessions'] as List? ?? const [] : const []);
        return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    }
    return const [];
  }

  Future<void> _join(String? url) async {
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا يوجد رابط اجتماع.')),
      );
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الاجتماع غير صالح.')),
      );
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح Google Meet.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الجلسات المباشرة'),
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
              return Center(child: Text(snapshot.error.toString()));
            }
            final list = snapshot.data ?? [];
            if (list.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لا توجد جلسات مباشرة مجدولة لهذا المستوى.\nتجهيز Meet من لوحة المدرّس يتطلب تكامل Google Calendar على الخادم.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: list.length,
              itemBuilder: (context, i) {
                final s = list[i];
                final title = s['title']?.toString() ?? s['id']?.toString() ?? 'جلسة';
                final meet = s['meetingUrl']?.toString() ?? s['meetUrl']?.toString();
                final start = s['startsAt']?.toString() ?? s['startTime']?.toString() ?? '';
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.video_call_outlined),
                    title: Text(title),
                    subtitle: Text(start),
                    trailing: FilledButton(
                      onPressed: () => _join(meet),
                      child: const Text('انضمام'),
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
