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
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null || enrollmentId.isEmpty) {
      throw Exception('يلزم تسجيل الطالب في الدورة لعرض الجلسات المنشورة.');
    }
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(enrollmentId)}'
      '/academies/${Uri.encodeComponent(widget.academyId)}'
      '/courses/${Uri.encodeComponent(widget.courseId)}'
      '/levels/${Uri.encodeComponent(widget.levelId)}/live-sessions',
    );
    final response = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      final message = switch (response.statusCode) {
        401 => 'انتهت جلسة الدخول. سجّل الدخول مجدداً.',
        403 => 'لا تملك تسجيلاً نشطاً يتيح الوصول إلى هذه الجلسات.',
        404 => 'المستوى أو الجلسات المنشورة غير موجودة.',
        >= 500 => 'تعذر تحميل الجلسات بسبب عطل في الخادم.',
        _ => 'تعذر تحميل الجلسات (HTTP ${response.statusCode}).',
      };
      throw Exception(message);
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) {
      throw const FormatException('استجابة الجلسات المباشرة غير صحيحة.');
    }
    return decoded
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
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
                final rawTitle = s['title'];
                final title = rawTitle is Map
                    ? (rawTitle['ar'] ?? rawTitle['en'] ?? s['id'] ?? 'جلسة').toString()
                    : (rawTitle?.toString() ?? s['id']?.toString() ?? 'جلسة');
                final meet = s['meetingUrl']?.toString() ?? s['meetUrl']?.toString();
                final rawStart = s['startsAt']?.toString() ?? s['startTime']?.toString() ?? '';
                final parsedStart = DateTime.tryParse(rawStart);
                final start = parsedStart == null
                    ? rawStart
                    : parsedStart.toLocal().toString();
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
