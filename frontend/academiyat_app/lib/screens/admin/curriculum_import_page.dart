import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';

class CurriculumImportPage extends StatefulWidget {
  const CurriculumImportPage({required this.academyId, super.key});

  final String academyId;

  @override
  State<CurriculumImportPage> createState() => _CurriculumImportPageState();
}

class _CurriculumImportPageState extends State<CurriculumImportPage> {
  final AuthService _auth = AuthService();
  bool _busy = false;
  String? _error;
  String? _fileName;
  Map<String, dynamic>? _preview;
  Uint8List? _packageBytes;
  String? _stagedBatchId;

  Future<void> _choosePackage() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
      _fileName = null;
      _packageBytes = null;
      _stagedBatchId = null;
    });

    try {
      final selection = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['zip'],
        allowMultiple: false,
        withData: true,
      );
      if (selection == null || selection.files.isEmpty) return;

      final file = selection.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('تعذر قراءة محتويات ملف ZIP. حاول اختيار الملف من الجهاز مباشرة.');
      }
      if (bytes.length > 128 * 1024 * 1024) {
        throw Exception('حجم ملف الحزمة يتجاوز الحد المسموح وهو 128 ميغابايت.');
      }

      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }

      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/preview',
      );
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/zip',
              'Accept': 'application/json',
            },
            body: bytes,
          )
          .timeout(const Duration(minutes: 3));

      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200 && decoded is Map) {
        setState(() {
          _fileName = file.name;
          _packageBytes = bytes;
          _preview = Map<String, dynamic>.from(decoded);
        });
        return;
      }

      if (response.statusCode == 403) {
        throw Exception('لا تملك صلاحية استيراد المناهج إلى هذه الأكاديمية.');
      }
      if (response.statusCode == 409) {
        throw Exception('يوجد منهج بالرمز نفسه داخل هذه الأكاديمية. غيّر رمز المنهج قبل إعادة المعاينة.');
      }
      if (response.statusCode == 413) {
        throw Exception('حجم الحزمة أكبر من الحد المسموح.');
      }
      if (response.statusCode == 415) {
        throw Exception('يجب اختيار ملف ZIP صالح.');
      }
      if (response.statusCode == 422 && decoded is Map) {
        final errors = (decoded['errors'] as List?)
                ?.map((value) => value.toString())
                .toList() ??
            const <String>[];
        final warnings = (decoded['warnings'] as List?)
                ?.map((value) => value.toString())
                .toList() ??
            const <String>[];
        setState(() {
          _fileName = file.name;
          _error = errors.isEmpty
              ? 'لم تجتز الحزمة فحص التحقق.'
              : errors.take(8).join('\n');
          _preview = {
            'valid': false,
            'errors': errors,
            'warnings': warnings,
          };
        });
        return;
      }

      final code = decoded is Map ? decoded['code']?.toString() : null;
      throw Exception(code ?? 'تعذر فحص الحزمة (HTTP ${response.statusCode}).');
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stagePackage() async {
    final bytes = _packageBytes;
    if (_busy || bytes == null || _preview?['valid'] != true || _stagedBatchId != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages',
      );
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/zip',
              'Accept': 'application/json',
            },
            body: bytes,
          )
          .timeout(const Duration(minutes: 3));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 201 && decoded is Map) {
        setState(() {
          _stagedBatchId = decoded['batchId']?.toString();
          _preview = {
            ...?_preview,
            'stageStatus': decoded['status'],
            'malwareScan': decoded['malwareScan'],
            'rightsReview': decoded['rightsReview'],
            'stageMessage': decoded['message'],
          };
        });
        return;
      }
      if (response.statusCode == 403) {
        throw Exception('لا تملك صلاحية حفظ دفعة الاستيراد.');
      }
      if (response.statusCode == 413) {
        throw Exception('حجم الحزمة أكبر من الحد المسموح.');
      }
      final code = decoded is Map ? decoded['code']?.toString() : null;
      final title = decoded is Map ? decoded['title']?.toString() : null;
      throw Exception(code ?? title ?? 'تعذر حفظ دفعة الاستيراد (HTTP ${response.statusCode}).');
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(String label, Object? value, IconData icon) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20),
                const SizedBox(height: 8),
                Text(
                  value?.toString() ?? '0',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(label, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final valid = preview?['valid'] == true;
    final errors = (preview?['errors'] as List?) ?? const [];
    final warnings = (preview?['warnings'] as List?) ?? const [];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('استيراد منهج من ZIP')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.inventory_2_outlined),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'معاينة حزمة المنهج',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'اختر حزمة Academiyat بصيغة ZIP تحتوي package.json وملفات الدورات والمستويات وبيان الوسائط. سيُفحص المحتوى دون حفظه أو نشره.',
                    ),
                    const SizedBox(height: 12),
                    const Text('الحد الأقصى للحزمة: 128 MB'),
                    const Text('الحد الأقصى للمحتوى بعد فك الضغط: 512 MB'),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _busy ? null : _choosePackage,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.folder_open),
                      label: Text(_busy ? 'جارٍ فحص الحزمة...' : 'اختيار ملف ZIP وفحصه'),
                    ),
                    if (_fileName != null) ...[
                      const SizedBox(height: 10),
                      Text('الملف: $_fileName'),
                    ],
                  ],
                ),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text(_error!),
                ),
              ),
            ],
            if (preview != null && valid) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.verified_outlined, color: Colors.green),
                          SizedBox(width: 8),
                          Text(
                            'اجتازت الحزمة الفحص الأولي',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text('اسم المنهج: ${preview['courseTitle'] ?? '—'}'),
                      Text('رمز المنهج: ${preview['courseId'] ?? '—'}'),
                      Text('رمز الحزمة: ${preview['packageId'] ?? '—'}'),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _metric('المستويات', preview['levelCount'], Icons.layers_outlined),
                          _metric('الوحدات', preview['unitCount'], Icons.folder_copy_outlined),
                        ],
                      ),
                      Row(
                        children: [
                          _metric('الدروس', preview['lessonCount'], Icons.menu_book_outlined),
                          _metric('الملفات', preview['assetCount'], Icons.attach_file),
                        ],
                      ),
                      if (warnings.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('ملاحظات تتطلب المراجعة:'),
                        for (final warning in warnings.take(12))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text('• $warning'),
                          ),
                      ],
                      const SizedBox(height: 12),
                      if (_stagedBatchId == null) ...[
                        const Text(
                          'المعاينة لا تحفظ الملفات. يمكنك حفظ هذه الحزمة الآن كدفعة معزولة للمراجعة.',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _stagePackage,
                          icon: const Icon(Icons.save_alt),
                          label: const Text('حفظ كدفعة معزولة للمراجعة'),
                        ),
                      ] else ...[
                        const Divider(height: 24),
                        const Row(
                          children: [
                            Icon(Icons.lock_outline),
                            SizedBox(width: 8),
                            Text('تم حفظ الدفعة في منطقة الحجر'),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText('رقم الدفعة: $_stagedBatchId'),
                        Text('فحص البرمجيات الخبيثة: ${preview['malwareScan'] ?? 'pending'}'),
                        Text('مراجعة الحقوق: ${preview['rightsReview'] ?? 'pending'}'),
                        Text(
                          'لم تُستخرج الأصول ولم يُعتمد المنهج أو يُنشر. يلزم فحص الأمان ومراجعة الحقوق قبل الاستيراد.',
                          style: TextStyle(color: Theme.of(context).colorScheme.error),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (preview != null && errors.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('أخطاء الحزمة'),
                      for (final error in errors.take(20))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('• $error'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
