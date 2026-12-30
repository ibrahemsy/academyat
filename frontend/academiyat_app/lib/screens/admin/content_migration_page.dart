import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef ContentMigrationPreviewLoader = Future<Map<String, dynamic>> Function();
typedef ContentMigrationBackfillRunner =
    Future<Map<String, dynamic>> Function({required bool apply});

class ContentMigrationPage extends StatefulWidget {
  const ContentMigrationPage({
    required this.academyId,
    this.loadPreview,
    this.runBackfill,
    super.key,
  });

  final String academyId;
  final ContentMigrationPreviewLoader? loadPreview;
  final ContentMigrationBackfillRunner? runBackfill;

  @override
  State<ContentMigrationPage> createState() => _ContentMigrationPageState();
}

class _ContentMigrationPageState extends State<ContentMigrationPage> {
  final AuthService _auth = AuthService();
  bool _busy = false;
  String? _error;
  String? _message;
  Map<String, dynamic>? _preview;
  Map<String, dynamic>? _dryRun;
  Map<String, dynamic>? _applied;

  @override
  void initState() {
    super.initState();
    _refreshPreview();
  }

  Future<Map<String, String>> _headers() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return {
      'Authorization': 'Bearer ' + token,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
  }

  Map<String, dynamic> _decode(List<int> bytes) {
    if (bytes.isEmpty) return <String, dynamic>{};
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map) throw const FormatException('استجابة الخادم غير صحيحة.');
    return Map<String, dynamic>.from(value);
  }

  Future<Map<String, dynamic>> _loadFromApi() async {
    final headers = await _headers();
    final uri = Uri.parse(
      apiBaseUrl +
      '/api/v1/admin/academies/' +
      Uri.encodeComponent(widget.academyId) +
      '/content-documents/migration-preview',
    );
    final response = await http.get(uri, headers: headers)
        .timeout(const Duration(seconds: 60));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) {
      throw Exception('لا تملك صلاحية مراجعة محتوى هذه الأكاديمية.');
    }
    if (response.statusCode == 503) {
      throw Exception('قاعدة PostgreSQL غير متاحة حالياً.');
    }
    final decoded = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Exception(decoded['code'] ?? decoded['title'] ?? 'تعذرت المعاينة.');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _backfillFromApi({required bool apply}) async {
    final headers = await _headers();
    final uri = Uri.parse(
      apiBaseUrl +
      '/api/v1/admin/academies/' +
      Uri.encodeComponent(widget.academyId) +
      '/content-documents/backfill',
    );
    final response = await http.post(
      uri,
      headers: headers,
      body: jsonEncode({'apply': apply}),
    ).timeout(const Duration(minutes: 3));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode == 403) {
      throw Exception('لا تملك صلاحية ترحيل محتوى هذه الأكاديمية.');
    }
    if (response.statusCode == 409) {
      throw Exception('تغيّرت ملفات المصدر أثناء الترحيل. أعد المعاينة قبل المحاولة.');
    }
    if (response.statusCode == 413) {
      throw Exception('تجاوز حجم مستندات الترحيل الحد المسموح.');
    }
    if (response.statusCode == 503) {
      throw Exception('قاعدة PostgreSQL غير متاحة حالياً.');
    }
    final decoded = _decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Exception(decoded['code'] ?? decoded['title'] ?? 'تعذر تنفيذ الترحيل.');
    }
    return decoded;
  }

  String _cleanError(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  int _number(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  Map<String, dynamic> _asMap(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  List<Map<String, dynamic>> _asList(Object? value) => value is List
      ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
      : <Map<String, dynamic>>[];

  static const Map<String, String> _labels = {
    'identical': 'متطابق',
    'conflict': 'تعارض',
    'missing_in_database': 'غير موجود في PostgreSQL',
    'database_ahead': 'قاعدة البيانات أحدث',
    'missing_database_version': 'إصدار غير موجود',
    'database_only': 'موجود في قاعدة البيانات فقط',
    'invalid_file': 'ملف غير صالح',
    'already_current': 'موجود مسبقاً',
    'would_insert': 'مرشح للإضافة',
    'inserted': 'تم ترحيله',
    'skipped_conflict': 'تعارض — تم التجاوز',
    'skipped_invalid': 'بيانات غير صالحة',
    'skipped_missing_course': 'الدورة الأم مفقودة',
  };

  String _label(Object? value) =>
      _labels[value?.toString() ?? ''] ?? value?.toString() ?? '—';

  int get _candidateCount => _asList(_dryRun?['courses']).fold<int>(
        0,
        (sum, item) => item['status'] == 'would_insert'
            ? sum + _number(item['candidateDocuments'])
            : sum,
      );

  Future<void> _refreshPreview() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
      _preview = null;
      _dryRun = null;
      _applied = null;
    });
    try {
      final result = await (widget.loadPreview?.call() ?? _loadFromApi());
      if (!mounted) return;
      setState(() {
        _preview = result;
        _message = 'اكتملت مقارنة الملفات مع PostgreSQL.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runDryRun() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
      _dryRun = null;
      _applied = null;
    });
    try {
      final result = await (widget.runBackfill?.call(apply: false) ??
          _backfillFromApi(apply: false));
      if (!mounted) return;
      setState(() {
        _dryRun = result;
        _message = 'اكتملت التجربة الجافة. لم تُكتب أي بيانات في قاعدة البيانات.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAndApply() async {
    if (_busy || _dryRun == null || _candidateCount == 0) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تأكيد ترحيل المستندات الناقصة'),
          content: Text(
            'سيتم إدراج ' +
                _candidateCount.toString() +
                ' مستنداً غير موجود في PostgreSQL ضمن الأكاديمية ' +
                widget.academyId +
                '.\n\nلن تُستبدل المستندات الموجودة. وستُتخطى الدورات التي تحتوي '
                'على تعارض أو اختلاف في الإصدارات أو روابط المستويات. '
                'ستبقى ملفات JSON كما هي.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('تنفيذ الترحيل'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true && mounted) await _applyBackfill();
  }

  Future<void> _applyBackfill() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
      _applied = null;
    });
    try {
      final result = await (widget.runBackfill?.call(apply: true) ??
          _backfillFromApi(apply: true));
      if (!mounted) return;
      setState(() {
        _applied = result;
        _message = 'انتهى الترحيل. راجع الدورات التي تم تجاوزها أدناه.';
      });
      final refreshed = await (widget.loadPreview?.call() ?? _loadFromApi());
      if (mounted) setState(() => _preview = refreshed);
    } catch (error) {
      if (mounted) setState(() => _error = _cleanError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(String label, int value, IconData icon) => Card(
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: Icon(icon),
          title: Text(label),
          trailing: Text(
            value.toString(),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      );

  Widget _countList(Map<String, dynamic> counts) {
    if (counts.isEmpty) return const Text('لا توجد نتائج.');
    final entries = counts.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return Column(
      children: entries
          .map((entry) => _metric(
                _label(entry.key),
                _number(entry.value),
                entry.key == 'conflict' || entry.key == 'invalid_file'
                    ? Icons.warning_amber_rounded
                    : Icons.description_outlined,
              ))
          .toList(),
    );
  }

  Widget _courseResults(Map<String, dynamic>? report) {
    if (report == null) return const SizedBox.shrink();
    final courses = _asList(report['courses']);
    if (courses.isEmpty) return const Text('لا توجد دورات في التقرير.');
    return Column(
      children: courses
          .map((course) => Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    course['status'] == 'skipped_conflict'
                        ? Icons.warning_amber_rounded
                        : Icons.menu_book_outlined,
                  ),
                  title: Text(course['courseId']?.toString() ?? '—'),
                  subtitle: Text(
                    _label(course['status']) +
                        ' • ' +
                        _number(course['candidateDocuments']).toString() +
                        ' مستند' +
                        (course['detail'] == null
                            ? ''
                            : '\n' + course['detail'].toString()),
                  ),
                  isThreeLine: course['detail'] != null,
                ),
              ))
          .toList(),
    );
  }

  Widget _sectionTitle(String title, {String? subtitle}) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('فحص وترحيل محتوى المناهج'),
          actions: [
            IconButton(
              tooltip: 'تحديث المعاينة',
              onPressed: _busy ? null : _refreshPreview,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refreshPreview,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الأكاديمية: ' + widget.academyId,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'تقارن الأداة ملفات الدورات والمستويات مع PostgreSQL. '
                        'ابدأ بالمعاينة ثم التجربة الجافة. لن تُضاف البيانات '
                        'إلى قاعدة البيانات إلا بعد تأكيدك الصريح.',
                      ),
                      if (_message != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _message!,
                          style: TextStyle(color: Theme.of(context).colorScheme.primary),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ],
                      if (_busy) ...[
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(),
                      ],
                    ],
                  ),
                ),
              ),
              if (preview != null) ...[
                _sectionTitle('ملخص المعاينة'),
                _metric('ملفات JSON المفحوصة', _number(preview['filesScanned']), Icons.folder_open_outlined),
                _metric('مستندات PostgreSQL', _number(preview['databaseDocumentsScanned']), Icons.storage_outlined),
                _metric('نتائج المقارنة', _number(preview['itemCount']), Icons.fact_check_outlined),
                if (preview['truncated'] == true)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'تم اختصار تفاصيل النتائج المعروضة؛ الأعداد الإجمالية لا تزال ظاهرة.',
                    ),
                  ),
                _sectionTitle('حالات المستندات'),
                _countList(_asMap(preview['counts'])),
                _sectionTitle('تفاصيل أول النتائج'),
                for (final item in _asList(preview['items']).take(30))
                  Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 7),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.article_outlined),
                      title: Text(
                        (item['documentType'] ?? '').toString() +
                            ' / ' +
                            (item['documentKey'] ?? '').toString(),
                      ),
                      subtitle: Text(
                        _label(item['status']) +
                            ' • الإصدار: ' +
                            (item['fileVersion'] ?? '—').toString() +
                            ' • ' +
                            (item['filePath'] ?? '').toString(),
                      ),
                    ),
                  ),
              ],
              _sectionTitle(
                'المرحلة الأولى: تجربة جافة',
                subtitle: 'تحسب المستندات التي يمكن إضافتها دون حفظ أي تغيير.',
              ),
              FilledButton.icon(
                onPressed: _busy || preview == null ? null : _runDryRun,
                icon: const Icon(Icons.science_outlined),
                label: const Text('تشغيل التجربة الجافة'),
              ),
              if (_dryRun != null) ...[
                _sectionTitle('نتيجة التجربة الجافة'),
                _metric('مستندات مرشحة للإضافة', _candidateCount, Icons.add_box_outlined),
                _metric('مستندات موجودة مسبقاً', _number(_dryRun!['alreadyPresentDocuments']), Icons.verified_outlined),
                _metric('دورات متخطاة', _number(_dryRun!['skippedCourses']), Icons.warning_amber_rounded),
                _courseResults(_dryRun),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _busy || _candidateCount == 0 ? null : _confirmAndApply,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('تأكيد ترحيل المستندات الناقصة'),
                ),
              ],
              if (_applied != null) ...[
                _sectionTitle('نتيجة الترحيل الفعلي'),
                _metric('دورات أُضيفت', _number(_applied!['insertedCourses']), Icons.menu_book_outlined),
                _metric('مستويات أُضيفت', _number(_applied!['insertedLevels']), Icons.layers_outlined),
                _metric('مستندات موجودة مسبقاً', _number(_applied!['alreadyPresentDocuments']), Icons.verified_outlined),
                _metric('دورات متخطاة', _number(_applied!['skippedCourses']), Icons.warning_amber_rounded),
                _courseResults(_applied),
              ],
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}
