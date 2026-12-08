import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'api_health_service.dart';

String _diagnosticErrorMessage(Object error) {
  if (error is SocketException) {
    return 'تعذر الاتصال بالشبكة. تحقق من عنوان الخادم واتصال الجهاز بالشبكة، ثم أعد الفحص.';
  }
  if (error is TimeoutException) {
    return 'انتهت مهلة الاتصال. تحقق من أن خدمة API تعمل وأن الشبكة تسمح بالوصول إليها.';
  }
  if (error is FormatException || error is ArgumentError) {
    return 'عنوان الخادم أو استجابة الجاهزية غير صالحة. راجع إعداد ACADEMIYAT_API_URL.';
  }
  return 'حدث خطأ غير متوقع أثناء فحص جاهزية الخادم. أعد المحاولة أو راجع سجلات API.';
}

class ApiDiagnosticsPage extends StatefulWidget {
  const ApiDiagnosticsPage({
    required this.apiBaseUrl,
    this.healthService,
    super.key,
  });

  final String apiBaseUrl;
  final ApiHealthService? healthService;

  @override
  State<ApiDiagnosticsPage> createState() => _ApiDiagnosticsPageState();
}

class _ApiDiagnosticsPageState extends State<ApiDiagnosticsPage> {
  late final ApiHealthService _service;
  late final bool _ownsService;
  late Future<ApiHealthSnapshot> _health;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.healthService == null;
    _service = widget.healthService ?? ApiHealthService();
    _health = _service.check(widget.apiBaseUrl);
  }

  @override
  void didUpdateWidget(covariant ApiDiagnosticsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiBaseUrl != widget.apiBaseUrl) {
      _health = _service.check(widget.apiBaseUrl);
    }
  }

  @override
  void dispose() {
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _health = _service.check(widget.apiBaseUrl);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('تشخيص الاتصال بالخادم'),
          actions: [
            IconButton(
              tooltip: 'إعادة الفحص',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'عنوان الخادم',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(widget.apiBaseUrl),
                    const SizedBox(height: 16),
                    const Text('فحص جاهزية الخدمة وقاعدة البيانات'),
                    const SizedBox(height: 12),
                    FutureBuilder<ApiHealthSnapshot>(
                      future: _health,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Row(
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 12),
                              Text('جارٍ فحص الاتصال...'),
                            ],
                          );
                        }

                        if (snapshot.hasError) {
                          return _DiagnosticStatus(
                            icon: Icons.cloud_off_outlined,
                            color: colors.error,
                            title: 'تعذر الوصول إلى الخادم',
                            detail: _diagnosticErrorMessage(snapshot.error!),
                          );
                        }

                        final result = snapshot.data!;
                        final detail = 'HTTP ' +
                            result.httpStatus.toString() +
                            ' • الخدمة: ' +
                            result.service +
                            ' • قاعدة البيانات: ' +
                            result.database +
                            ' • الإصدار: ' +
                            result.version;

                        return _DiagnosticStatus(
                          icon: result.isReady
                              ? Icons.cloud_done_outlined
                              : Icons.warning_amber_rounded,
                          color:
                              result.isReady ? colors.primary : colors.error,
                          title: result.isReady
                              ? 'الخادم وقاعدة البيانات يعملان'
                              : 'الخادم غير جاهز',
                          detail: detail,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ملاحظات استكشاف الأخطاء',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 10),
                    Text('• تأكد من تشغيل خدمة API وقاعدة PostgreSQL.'),
                    Text(
                      '• في نسخة Windows المحلية استخدم http://localhost:8080.',
                    ),
                    Text(
                      '• في محاكي Android استخدم عنوان المضيف 10.0.2.2 '
                      'بدلاً من localhost.',
                    ),
                    Text(
                      '• في النشر العام يجب استخدام عنوان HTTPS الصحيح للخادم.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiagnosticStatus extends StatelessWidget {
  const _DiagnosticStatus({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(detail),
            ],
          ),
        ),
      ],
    );
  }
}
