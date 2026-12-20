import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef LiveSessionsLoader = Future<List<Map<String, dynamic>>> Function();
typedef MeetingOpener = Future<void> Function(String url);

class LiveSessionsPage extends StatefulWidget {
  const LiveSessionsPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    this.enrollmentId,
    this.loadSessions,
    this.openMeeting,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final String? enrollmentId;
  final LiveSessionsLoader? loadSessions;
  final MeetingOpener? openMeeting;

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

  Future<List<Map<String, dynamic>>> _load() {
    final loader = widget.loadSessions;
    return loader == null ? _loadFromApi() : loader();
  }

  Future<List<Map<String, dynamic>>> _loadFromApi() async {
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null || enrollmentId.trim().isEmpty) {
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
    final sessions = <Map<String, dynamic>>[];
    for (var index = 0; index < decoded.length; index++) {
      final item = decoded[index];
      if (item is! Map) {
        throw FormatException('بيانات الجلسة رقم ${index + 1} غير صحيحة.');
      }
      sessions.add(Map<String, dynamic>.from(item));
    }
    return sessions;
  }

  Future<void> _join(String? url) async {
    final uri = url == null ? null : Uri.tryParse(url.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رابط الاجتماع غير صالح أو غير آمن.')),
      );
      return;
    }
    try {
      final opener = widget.openMeeting;
      if (opener != null) {
        await opener(uri.toString());
        return;
      }
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح رابط الاجتماع.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ أثناء فتح رابط الاجتماع.')),
        );
      }
    }
  }

  void _refresh() {
    setState(() { _future = _load(); });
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
              tooltip: 'تحديث الجلسات',
              onPressed: _refresh,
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
              final message = snapshot.error.toString().replaceFirst('Exception: ', '');
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off_outlined,
                          size: 44, color: Theme.of(context).colorScheme.error),
                      const SizedBox(height: 12),
                      Text(message, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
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
                      const Icon(Icons.video_call_outlined, size: 48),
                      const SizedBox(height: 12),
                      const Text(
                        'لا توجد جلسات مباشرة مجدولة لهذا المستوى حالياً.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'ستظهر الجلسات المنشورة هنا عند إضافتها من لوحة المدرّس.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('تحديث'),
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
                final session = list[i];
                final rawTitle = session['title'];
                final title = rawTitle is Map
                    ? (rawTitle['ar'] ?? rawTitle['en'] ?? session['id'] ?? 'جلسة').toString()
                    : (rawTitle?.toString() ?? session['id']?.toString() ?? 'جلسة');
                final meetingUrl = session['meetingUrl']?.toString() ??
                    session['meetUrl']?.toString();
                final rawStart = session['startsAt']?.toString() ??
                    session['startTime']?.toString() ?? '';
                final parsedStart = DateTime.tryParse(rawStart);
                final start = parsedStart == null
                    ? (rawStart.isEmpty ? 'موعد الجلسة غير محدد' : rawStart)
                    : parsedStart.toLocal().toString();
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.video_call_outlined),
                    title: Text(title),
                    subtitle: Text(start),
                    trailing: FilledButton(
                      onPressed: () => _join(meetingUrl),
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
