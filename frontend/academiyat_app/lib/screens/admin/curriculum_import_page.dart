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
  Map<String, dynamic>? _batchDetails;
  String? _statusMessage;
  Map<String, dynamic>? _importResult;
  List<Map<String, dynamic>> _recentBatches = const [];

  @override
  void initState() {
    super.initState();
    _loadRecentBatches();
  }

  Future<void> _loadRecentBatches() async {
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages?take=15',
      );
      final response = await http.get(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        return;
      }
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map || decoded['items'] is! List) return;
      final items = (decoded['items'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
      if (mounted) setState(() => _recentBatches = items);
    } catch (_) {
      // The page remains usable for a new package when the batch history is unavailable.
    }
  }

  Future<void> _openExistingBatch(String batchId) async {
    if (_busy || batchId.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
      _stagedBatchId = batchId;
      _batchDetails = null;
      _importResult = null;
      _packageBytes = null;
      _fileName = 'دفعة محفوظة';
    });
    try {
      await _refreshBatchDetails();
      final manifest = _batchDetails?['manifest'];
      if (manifest is Map && mounted) {
        setState(() {
          _preview = {
            'valid': true,
            'packageId': manifest['packageId'],
            'courseId': manifest['courseId'],
            'courseTitle': manifest['courseTitle'],
            'levelCount': manifest['levelCount'],
            'unitCount': manifest['unitCount'],
            'lessonCount': manifest['lessonCount'],
            'assetCount': manifest['assetCount'],
            'warnings': const <String>[],
          };
        });
      }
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

  Future<void> _choosePackage() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
      _fileName = null;
      _packageBytes = null;
      _stagedBatchId = null;
      _batchDetails = null;
      _statusMessage = null;
      _importResult = null;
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
        await _refreshBatchDetails();
        await _loadRecentBatches();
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

  Future<Map<String, String>> _authHeaders() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return {'Authorization': 'Bearer $token', 'Accept': 'application/json'};
  }

  Future<void> _refreshBatchDetails() async {
    final batchId = _stagedBatchId;
    if (batchId == null) return;
    final headers = await _authHeaders();
    final uri = Uri.parse(
      '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId',
    );
    final response = await http.get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل بيانات دفعة الاستيراد (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('استجابة دفعة الاستيراد غير صحيحة.');
    if (mounted) {
      setState(() => _batchDetails = Map<String, dynamic>.from(decoded));
    }
  }

  Future<void> _scanBatch() async {
    final batchId = _stagedBatchId;
    if (_busy || batchId == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId/security-scan',
      );
      final response = await http.post(uri, headers: headers)
          .timeout(const Duration(minutes: 5));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 503) {
        throw Exception(
          'ماسح ClamAV غير متاح. شغّله في Docker أولاً: docker compose --env-file .env -f docker-compose.local.yml --profile content-import up -d clamav',
        );
      }
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إتمام فحص الملفات (HTTP ${response.statusCode}).');
      }
      await _refreshBatchDetails();
      if (mounted) {
        setState(() {
          _statusMessage = decoded['message']?.toString() ?? 'اكتمل فحص الملفات.';
        });
      }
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

  Future<void> _cancelBatch() async {
    final batchId = _stagedBatchId;
    if (_busy || batchId == null) return;
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إلغاء دفعة الاستيراد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'سيُمنع استيراد هذه الدفعة وسيُحذف ملف ZIP من منطقة الحجر. يبقى سجل العملية للمراجعة والتدقيق.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'سبب الإلغاء (اختياري)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إبقاء الدفعة'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    final cancellationReason = reason.text.trim();
    reason.dispose();
    if (confirmed != true) return;

    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId/cancel',
      ).replace(
        queryParameters: cancellationReason.isEmpty
            ? null
            : {'reason': cancellationReason},
      );
      final response = await http.post(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إلغاء الدفعة (HTTP ${response.statusCode}).');
      }
      await _refreshBatchDetails();
      await _loadRecentBatches();
      if (mounted) {
        setState(() {
          _statusMessage = decoded['message']?.toString() ??
              'تم إلغاء الدفعة.';
        });
      }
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

  Future<void> _approveBatch() async {
    final batchId = _stagedBatchId;
    final report = _batchDetails?['validationReport'];
    if (_busy || batchId == null || report is! Map
        || report['malwareScan'] != 'clean'
        || report['rightsReview'] != 'complete'
        || _batchDetails?['status'] != 'validated') {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId/approve',
      );
      final response = await http.post(uri, headers: headers)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200 && decoded is Map) {
        await _refreshBatchDetails();
        await _loadRecentBatches();
        if (mounted) {
          setState(() {
            _statusMessage = decoded['message']?.toString() ??
                'تم اعتماد الدفعة وأصبحت جاهزة للاستيراد.';
          });
        }
        return;
      }
      final code = decoded is Map ? decoded['code']?.toString() : null;
      throw Exception(code ?? 'تعذر اعتماد الدفعة (HTTP ${response.statusCode}).');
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

  Future<void> _importBatch() async {
    final batchId = _stagedBatchId;
    final report = _batchDetails?['validationReport'];
    if (_busy || batchId == null || report is! Map
        || report['malwareScan'] != 'clean'
        || report['rightsReview'] != 'complete'
        || _batchDetails?['status'] != 'approved') {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId/import',
      );
      final response = await http.post(uri, headers: headers)
          .timeout(const Duration(minutes: 5));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode == 200 && decoded is Map) {
        if (mounted) {
          setState(() {
            _importResult = Map<String, dynamic>.from(decoded);
            _statusMessage = decoded['message']?.toString() ??
                'تم استيراد المنهج كمسودة خاصة.';
          });
        }
        await _refreshBatchDetails();
        await _loadRecentBatches();
        return;
      }
      if (response.statusCode == 409 || response.statusCode == 422) {
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code ?? 'لم تستوفِ الدفعة شروط الاستيراد النهائي.');
      }
      if (response.statusCode == 503) {
        throw Exception('خدمة التخزين أو قاعدة البيانات غير متاحة حالياً.');
      }
      final title = decoded is Map ? decoded['title']?.toString() : null;
      throw Exception(title ?? 'فشل الاستيراد (HTTP ${response.statusCode}).');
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

  Future<void> _reviewAssetRights(Map asset) async {
    final batchId = _stagedBatchId;
    final assetId = asset['assetId']?.toString();
    if (_busy || batchId == null || assetId == null || assetId.isEmpty) return;

    var status = (asset['rightsStatus']?.toString().trim().isNotEmpty ?? false)
        ? asset['rightsStatus'].toString()
        : 'unknown';
    final license = TextEditingController(text: asset['licenseId']?.toString() ?? '');
    final attribution = TextEditingController(text: asset['attribution']?.toString() ?? '');
    final decision = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('مراجعة حقوق: ${asset['fileName'] ?? assetId}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: status,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'حالة حقوق الاستخدام',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'owned', child: Text('مملوك للأكاديمية')),
                    DropdownMenuItem(value: 'licensed', child: Text('مرخّص للاستخدام')),
                    DropdownMenuItem(value: 'public_domain', child: Text('ملك عام')),
                    DropdownMenuItem(value: 'creative_commons', child: Text('رخصة المشاع الإبداعي')),
                    DropdownMenuItem(value: 'permission_required', child: Text('يتطلب إذناً')),
                    DropdownMenuItem(value: 'unknown', child: Text('غير معروف')),
                    DropdownMenuItem(value: 'rejected', child: Text('مرفوض')),
                  ],
                  onChanged: (value) => setDialogState(() => status = value ?? status),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: license,
                  decoration: const InputDecoration(
                    labelText: 'معرّف الرخصة أو رابطها',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: attribution,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'الإسناد أو اسم صاحب الحقوق',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop({
                'status': status,
                'licenseId': license.text.trim(),
                'attribution': attribution.text.trim(),
              }),
              child: const Text('حفظ المراجعة'),
            ),
          ],
        ),
      ),
    );
    license.dispose();
    attribution.dispose();
    if (decision == null) return;

    setState(() {
      _busy = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final headers = await _authHeaders();
      final uri = Uri.parse(
        '$apiBaseUrl/api/v1/admin/academies/${Uri.encodeComponent(widget.academyId)}/curriculum-imports/stages/$batchId/assets/${Uri.encodeComponent(assetId)}/rights',
      );
      final response = await http.put(
        uri,
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode(decision),
      ).timeout(const Duration(seconds: 30));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final decoded = response.bodyBytes.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['code']?.toString() : null;
        throw Exception(code ?? 'تعذر حفظ مراجعة الحقوق (HTTP ${response.statusCode}).');
      }
      await _refreshBatchDetails();
      if (mounted) {
        setState(() {
          _statusMessage = decoded['message']?.toString() ?? 'تم حفظ قرار حقوق الاستخدام.';
        });
      }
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
    final batch = _batchDetails;
    final validationReport = batch?['validationReport'] is Map
        ? Map<String, dynamic>.from(batch!['validationReport'] as Map)
        : <String, dynamic>{};
    final batchAssets = (batch?['assets'] as List?)?.whereType<Map>().toList() ?? const <Map>[];
    final malwareScan = validationReport['malwareScan']?.toString() ?? 'pending';
    final rightsReview = validationReport['rightsReview']?.toString() ?? 'pending';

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
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_statusMessage!),
                ),
              ),
            ],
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
            if (_recentBatches.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'دفعات الاستيراد المحفوظة',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          IconButton(
                            tooltip: 'تحديث القائمة',
                            onPressed: _busy ? null : _loadRecentBatches,
                            icon: const Icon(Icons.refresh),
                          ),
                        ],
                      ),
                      for (final saved in _recentBatches.take(15)) ...[
                        const Divider(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    saved['courseTitle']?.toString() ??
                                        saved['courseId']?.toString() ?? 'منهج',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    'الحالة: ${saved['status'] ?? '—'} • الفحص: ${saved['malwareScan'] ?? 'pending'} • الحقوق: ${saved['rightsReview'] ?? 'pending'}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _openExistingBatch(
                                        saved['batchId']?.toString() ?? '',
                                      ),
                              child: const Text('فتح'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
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
            if (batch != null && _stagedBatchId != null) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'مراجعة دفعة الاستيراد',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text('الحالة: ${batch['status'] ?? '—'}'),
                      Text('فحص ClamAV: $malwareScan'),
                      Text('مراجعة الحقوق: $rightsReview'),
                      if (['validated', 'failed', 'approved'].contains(batch['status'])) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _cancelBatch,
                          icon: const Icon(Icons.cancel_outlined),
                          label: const Text('إلغاء دفعة الاستيراد'),
                        ),
                      ],
                      if (batch['status'] == 'cancelled') ...[
                        const SizedBox(height: 8),
                        const Text(
                          'أُلغيت هذه الدفعة. لا يمكن استيرادها، وسجلها محفوظ للتدقيق.',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                      if (malwareScan != 'clean' && batch['status'] == 'validated') ...[
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _busy ? null : _scanBatch,
                          icon: const Icon(Icons.shield_outlined),
                          label: const Text('فحص جميع الملفات أمنياً'),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'يتطلب تشغيل خدمة ClamAV الاختيارية قبل الفحص. لا يسمح النظام بالمتابعة عند غياب الماسح.',
                        ),
                      ],
                      if (malwareScan == 'clean') ...[
                        const SizedBox(height: 12),
                        const Text('الأصول والملفات:'),
                        for (final asset in batchAssets) ...[
                          const Divider(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.insert_drive_file_outlined, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      asset['fileName']?.toString() ?? 'ملف',
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      'الفحص: ${asset['status'] ?? '—'} • الحقوق: ${asset['rightsStatus'] ?? 'unknown'}',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: _busy ? null : () => _reviewAssetRights(asset),
                                child: const Text('مراجعة الحقوق'),
                              ),
                            ],
                          ),
                        ],
                      ],
                      if (rightsReview == 'complete' && batch['status'] == 'validated') ...[
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _busy ? null : _approveBatch,
                          icon: const Icon(Icons.verified_user_outlined),
                          label: const Text('اعتماد دفعة الاستيراد'),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'الاعتماد خطوة مستقلة بعد الفحص الأمني ومراجعة الحقوق. لن يبدأ إنشاء الدورة قبل تنفيذ الاعتماد.',
                        ),
                      ] else if (batch['status'] == 'approved') ...[
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _busy ? null : _importBatch,
                          icon: const Icon(Icons.playlist_add_check_circle_outlined),
                          label: const Text('استيراد المنهج كمسودة خاصة'),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'تم اعتماد الدفعة. سينشئ النظام الدورة ومستوياتها ومكتبة مفاهيمها كمسودات خاصة، دون نشر تلقائي للطلاب.',
                        ),
                      ] else if (batch['status'] == 'imported') ...[
                        const SizedBox(height: 14),
                        const Row(
                          children: [
                            Icon(Icons.check_circle_outline, color: Colors.green),
                            SizedBox(width: 8),
                            Text(
                              'اكتمل الاستيراد وأُنشئت المسودة الخاصة',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        if (_importResult?['courseId'] != null)
                          SelectableText('رمز الدورة: ${_importResult!['courseId']}'),
                        if (_importResult != null)
                          Text(
                            'المستويات: ${_importResult!['importedLevels'] ?? 0} • الأصول: ${_importResult!['importedAssets'] ?? 0} • المفاهيم: ${_importResult!['importedConcepts'] ?? 0}',
                          ),
                        const Text(
                          'انتقل إلى محرر المنهج لاستكمال المراجعة التعليمية والموافقة قبل النشر.',
                        ),
                      ] else ...[
                        const SizedBox(height: 12),
                        const Text(
                          'لا يمكن اعتماد الاستيراد قبل إكمال الفحص الأمني ومراجعة حقوق جميع الأصول.',
                          style: TextStyle(fontWeight: FontWeight.w600),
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
