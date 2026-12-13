import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../services/media_service.dart';
import '../../services/auth_service.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';

class EducatorCredentialsPage extends StatefulWidget {
  const EducatorCredentialsPage({super.key});

  @override
  State<EducatorCredentialsPage> createState() => _EducatorCredentialsPageState();
}

class _EducatorCredentialsPageState extends State<EducatorCredentialsPage> {
  final _media = MediaService();
  final _auth = AuthService();
  final _title = TextEditingController();
  final _organization = TextEditingController();
  final _country = TextEditingController();
  String _type = 'degree';
  String? _storageKey;
  String? _fileName;
  bool _uploading = false;
  bool _saving = false;
  String? _message;
  bool _isError = false;

  @override
  void dispose() {
    _title.dispose();
    _organization.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _chooseAndUpload() async {
    if (_uploading || _saving) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      setState(() {
        _uploading = true;
        _message = null;
        _storageKey = null;
        _fileName = file.name;
      });
      final uploaded = await _media.uploadCredentialEvidence(file);
      if (!mounted) return;
      setState(() {
        _storageKey = uploaded['evidenceStorageKey']?.toString();
        _message = 'تم رفع المستند بصورة خاصة. أكمل بيانات الشهادة ثم احفظها.';
        _isError = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
        _fileName = null;
      });
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _saveCredential() async {
    if (_saving || _storageKey == null) {
      setState(() {
        _message = 'ارفع مستند PDF أولاً.';
        _isError = true;
      });
      return;
    }
    if (_title.text.trim().isEmpty || _organization.text.trim().isEmpty) {
      setState(() {
        _message = 'أدخل عنوان المؤهل والجهة المانحة.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/credentials'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'credentialType': _type,
          'title': _title.text.trim(),
          'issuingOrganization': _organization.text.trim(),
          'issuingCountry': _country.text.trim().isEmpty ? null : _country.text.trim().toUpperCase(),
          'evidenceStorageKey': _storageKey,
        }),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر حفظ بيانات الاعتماد (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم حفظ المؤهل وإرفاق مستنده. يمكنك تقديمه للمراجعة من قائمة الاعتمادات.';
        _isError = false;
        _storageKey = null;
        _fileName = null;
        _title.clear();
        _organization.clear();
        _country.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('اعتمادات المدرّس')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'أرفق الشهادات والمؤهلات والخبرات المهنية لإرسالها إلى إدارة المنصة للتحقق. المستندات خاصة ولا تظهر في الملف العام.',
                ),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: _type,
              decoration: const InputDecoration(
                labelText: 'نوع الاعتماد',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'degree', child: Text('شهادة جامعية')),
                DropdownMenuItem(value: 'teaching_certificate', child: Text('شهادة تدريس')),
                DropdownMenuItem(value: 'professional_license', child: Text('ترخيص مهني')),
                DropdownMenuItem(value: 'experience', child: Text('إثبات خبرة')),
                DropdownMenuItem(value: 'other', child: Text('أخرى')),
              ],
              onChanged: _saving || _uploading ? null : (value) {
                if (value != null) setState(() => _type = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'اسم الشهادة أو المؤهل',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _organization,
              decoration: const InputDecoration(
                labelText: 'الجهة المانحة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _country,
              maxLength: 2,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'رمز الدولة (اختياري، حرفان)',
                border: OutlineInputBorder(),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _uploading || _saving ? null : _chooseAndUpload,
              icon: _uploading
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: Text(_uploading ? 'جارٍ رفع المستند...' : 'اختيار مستند PDF ورفعه'),
            ),
            if (_fileName != null) ...[
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_outlined),
                title: Text(_fileName!),
                subtitle: Text(_storageKey == null ? 'لم يكتمل الرفع' : 'تم الرفع بأمان'),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving || _uploading ? null : _saveCredential,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الاعتماد'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                style: TextStyle(color: _isError ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.primary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
