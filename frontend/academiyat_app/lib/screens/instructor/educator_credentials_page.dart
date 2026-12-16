import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../services/media_service.dart';
import '../../services/auth_service.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';

typedef EducatorCategoriesLoader = Future<List<Map<String, dynamic>>> Function();

class EducatorCredentialsPage extends StatefulWidget {
  const EducatorCredentialsPage({
    this.loadProfile,
    this.loadCredentials,
    this.loadCategories,
    super.key,
  });

  /// Optional sources make profile and credential states testable without an API.
  final Future<Map<String, dynamic>?> Function()? loadProfile;
  final Future<List<Map<String, dynamic>>> Function()? loadCredentials;
  final EducatorCategoriesLoader? loadCategories;

  @override
  State<EducatorCredentialsPage> createState() => _EducatorCredentialsPageState();
}

class _EducatorCredentialsPageState extends State<EducatorCredentialsPage> {
  final _media = MediaService();
  final _auth = AuthService();
  final _profileName = TextEditingController();
  final _profileBio = TextEditingController();
  final _countryCode = TextEditingController();
  final _timeZone = TextEditingController();
  final _experienceYears = TextEditingController();
  final _title = TextEditingController();
  final _organization = TextEditingController();
  final _country = TextEditingController();
  String _type = 'degree';
  String? _storageKey;
  String? _fileName;
  bool _profileReady = false;
  bool _publicProfile = false;
  bool _checkingProfile = true;
  bool _creatingProfile = false;
  bool _uploading = false;
  bool _saving = false;
  bool _loadingCredentials = false;
  List<Map<String, dynamic>> _credentials = [];
  List<Map<String, dynamic>> _categories = [];
  final Set<String> _selectedCategoryCodes = {};
  final Set<String> _selectedLanguages = {};
  final Set<String> _selectedTeachingModes = {};
  String? _message;
  bool _isError = false;

  static const _languageLabels = <String, String>{
    'ar': 'العربية',
    'en': 'الإنجليزية',
    'fr': 'الفرنسية',
    'tr': 'التركية',
    'de': 'الألمانية',
    'es': 'الإسبانية',
    'ru': 'الروسية',
    'zh': 'الصينية',
    'it': 'الإيطالية',
    'pt': 'البرتغالية',
  };

  static const _teachingModeLabels = <String, String>{
    'online': 'عن بُعد',
    'in_person': 'حضوري',
    'hybrid': 'مدمج',
  };

  @override
  void initState() {
    super.initState();
    _checkProfile();
  }

  @override
  void dispose() {
    _profileName.dispose();
    _profileBio.dispose();
    _countryCode.dispose();
    _timeZone.dispose();
    _experienceYears.dispose();
    _title.dispose();
    _organization.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    final rows = widget.loadCategories != null
        ? await widget.loadCategories!()
        : await _fetchCategories();
    if (!mounted) return;
    setState(() => _categories = rows);
  }

  Future<List<Map<String, dynamic>>> _fetchCategories() async {
    final response = await http.get(
      Uri.parse('$apiBaseUrl/api/v1/educator/categories'),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل مجالات التدريس (HTTP ${response.statusCode}).');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) throw const FormatException('قائمة مجالات التدريس غير صحيحة.');
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => item['code'] is String && (item['code'] as String).isNotEmpty)
        .toList(growable: false);
  }

  Widget _profileFields() {
    final enabled = !_creatingProfile && !_saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          enabled: enabled,
          controller: _profileName,
          decoration: const InputDecoration(
            labelText: 'الاسم المهني',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          enabled: enabled,
          controller: _profileBio,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'نبذة مهنية (اختياري)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          enabled: enabled,
          controller: _countryCode,
          maxLength: 2,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'رمز الدولة (اختياري، حرفان)',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          enabled: enabled,
          controller: _timeZone,
          decoration: const InputDecoration(
            labelText: 'المنطقة الزمنية (اختياري)',
            hintText: 'Europe/London',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          enabled: enabled,
          controller: _experienceYears,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'سنوات الخبرة (اختياري، 0–80)',
            border: OutlineInputBorder(),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('إظهار الملف المهني للعامة'),
          value: _publicProfile,
          onChanged: !enabled ? null : (value) => setState(() => _publicProfile = value),
        ),
        const SizedBox(height: 8),
        Text('لغات التدريس', style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _languageLabels.entries.map((entry) => FilterChip(
            label: Text(entry.value),
            selected: _selectedLanguages.contains(entry.key),
            onSelected: !enabled ? null : (selected) => setState(() {
              if (selected) {
                _selectedLanguages.add(entry.key);
              } else {
                _selectedLanguages.remove(entry.key);
              }
            }),
          )).toList(),
        ),
        const SizedBox(height: 12),
        Text('أنماط التدريس', style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _teachingModeLabels.entries.map((entry) => FilterChip(
            label: Text(entry.value),
            selected: _selectedTeachingModes.contains(entry.key),
            onSelected: !enabled ? null : (selected) => setState(() {
              if (selected) {
                _selectedTeachingModes.add(entry.key);
              } else {
                _selectedTeachingModes.remove(entry.key);
              }
            }),
          )).toList(),
        ),
        const SizedBox(height: 12),
        Text('مجالات الاختصاص', style: Theme.of(context).textTheme.titleSmall),
        if (_categories.isEmpty)
          const Text('لا توجد مجالات تدريس متاحة حالياً.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _categories.map((category) {
              final code = category['code'] as String;
              final rawName = category['displayName'];
              final label = rawName is Map
                  ? (rawName['ar'] ?? rawName['en'] ?? code).toString()
                  : code;
              return FilterChip(
                label: Text(label),
                selected: _selectedCategoryCodes.contains(code),
                onSelected: !enabled ? null : (selected) => setState(() {
                  if (selected) {
                    _selectedCategoryCodes.add(code);
                  } else {
                    _selectedCategoryCodes.remove(code);
                  }
                }),
              );
            }).toList(),
          ),
      ],
    );
  }

  bool _profileSelectionsAreValid() =>
      _selectedLanguages.isNotEmpty &&
      _selectedTeachingModes.isNotEmpty &&
      _selectedCategoryCodes.isNotEmpty;

  bool _profileMetadataIsValid() {
    final country = _countryCode.text.trim();
    if (country.isNotEmpty && !RegExp(r'^[A-Za-z]{2}

  Map<String, dynamic> _profileRequestBody() => {
    'displayName': _profileName.text.trim(),
    'biography': _profileBio.text.trim(),
    'countryCode': _countryCode.text.trim().isEmpty ? null : _countryCode.text.trim().toUpperCase(),
    'timeZone': _timeZone.text.trim().isEmpty ? null : _timeZone.text.trim(),
    'experienceYears': _experienceYears.text.trim().isEmpty ? null : int.tryParse(_experienceYears.text.trim()),
    'languages': _selectedLanguages.toList()..sort(),
    'teachingModes': _selectedTeachingModes.toList()..sort(),
    'publicProfile': _publicProfile,
    'categoryCodes': _selectedCategoryCodes.toList()..sort(),
  };

  Future<void> _saveAndSubmitProfile() async {
    if (_saving) return;
    if (_profileName.text.trim().isEmpty) {
      setState(() { _message = 'أدخل الاسم المهني.'; _isError = true; });
      return;
    }
    if (!_profileSelectionsAreValid()) {
      setState(() {
        _message = 'اختر لغة تدريس واحدة ونمط تدريس واحداً ومجال اختصاص واحداً على الأقل.';
        _isError = true;
      });
      return;
    }
    if (!_profileMetadataIsValid()) {
      setState(() {
        _message = 'تحقق من رمز الدولة (حرفان) وعدد سنوات الخبرة (0–80).';
        _isError = true;
      });
      return;
    }
    setState(() { _saving = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final headers = {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final saveResponse = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: headers,
        body: jsonEncode(_profileRequestBody()),
      ).timeout(const Duration(seconds: 20));
      if (saveResponse.statusCode != 200) {
        final body = saveResponse.body.isEmpty ? {} : jsonDecode(utf8.decode(saveResponse.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر حفظ ملف المدرّس (HTTP ${saveResponse.statusCode}).');
      }
      final submitResponse = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile/submit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (submitResponse.statusCode != 200) {
        final body = submitResponse.body.isEmpty ? {} : jsonDecode(utf8.decode(submitResponse.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = code == 'profile_incomplete'
            ? 'أكمل الاسم ولغات التدريس وأنماط التدريس ومجال الاختصاص.'
            : 'تعذر إرسال الملف للمراجعة (HTTP ${submitResponse.statusCode}).';
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم حفظ ملف المدرّس وإرساله إلى إدارة المنصة للمراجعة.';
        _isError = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkProfile() async {
    if (mounted) setState(() {
      _checkingProfile = true;
      _message = null;
      _isError = false;
    });
    try {
      await _loadCategories();
      if (!mounted) return;
      if (widget.loadProfile != null) {
        final body = await widget.loadProfile!();
        if (!mounted) return;
        if (body == null) {
          setState(() => _checkingProfile = false);
          return;
        }
        setState(() {
          _profileReady = true;
          _profileName.text = body['displayName']?.toString() ?? '';
          _profileBio.text = body['biography']?.toString() ?? '';
          _countryCode.text = body['countryCode']?.toString() ?? '';
          _timeZone.text = body['timeZone']?.toString() ?? '';
          _experienceYears.text = body['experienceYears']?.toString() ?? '';
          _publicProfile = body['publicProfile'] == true;
          _selectedLanguages
            ..clear()
            ..addAll((body['languages'] is List ? (body['languages'] as List) : const []).whereType<String>());
          _selectedTeachingModes
            ..clear()
            ..addAll((body['teachingModes'] is List ? (body['teachingModes'] as List) : const []).whereType<String>());
          _selectedCategoryCodes
            ..clear()
            ..addAll((body['categories'] is List ? (body['categories'] as List) : const []).whereType<String>());
          _checkingProfile = false;
        });
        await _loadCredentials();
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is! Map) throw const FormatException('بيانات ملف المدرّس غير صحيحة.');
        if (mounted) setState(() {
          _profileReady = true;
          _profileName.text = body['displayName']?.toString() ?? '';
          _profileBio.text = body['biography']?.toString() ?? '';
          _countryCode.text = body['countryCode']?.toString() ?? '';
          _timeZone.text = body['timeZone']?.toString() ?? '';
          _experienceYears.text = body['experienceYears']?.toString() ?? '';
          _publicProfile = body['publicProfile'] == true;
          _selectedLanguages
            ..clear()
            ..addAll((body['languages'] is List ? (body['languages'] as List) : const []).whereType<String>());
          _selectedTeachingModes
            ..clear()
            ..addAll((body['teachingModes'] is List ? (body['teachingModes'] as List) : const []).whereType<String>());
          _selectedCategoryCodes
            ..clear()
            ..addAll((body['categories'] is List ? (body['categories'] as List) : const []).whereType<String>());
          _checkingProfile = false;
        });
        await _loadCredentials();
        return;
      }
      if (response.statusCode != 404) {
        throw Exception('تعذر التحقق من ملف المدرّس (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() => _checkingProfile = false);
    } catch (error) {
      if (mounted) setState(() {
        _checkingProfile = false;
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
  }

  Future<void> _createProfile() async {
    if (_creatingProfile || _profileName.text.trim().isEmpty) {
      setState(() { _message = 'أدخل اسم المدرّس أولاً.'; _isError = true; });
      return;
    }
    if (!_profileSelectionsAreValid()) {
      setState(() {
        _message = 'اختر لغة تدريس واحدة ونمط تدريس واحداً ومجال اختصاص واحداً على الأقل.';
        _isError = true;
      });
      return;
    }
    if (!_profileMetadataIsValid()) {
      setState(() {
        _message = 'تحقق من رمز الدولة (حرفان) وعدد سنوات الخبرة (0–80).';
        _isError = true;
      });
      return;
    }
    setState(() { _creatingProfile = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(_profileRequestBody()),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إنشاء ملف المدرّس (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() {
        _profileReady = true;
        _message = 'تم إنشاء ملف المدرّس. يمكنك الآن إضافة الاعتمادات.';
        _isError = false;
      });
      await _loadCredentials();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _creatingProfile = false);
    }
  }

  Future<void> _loadCredentials() async {
    if (_loadingCredentials || !_profileReady) return;
    setState(() => _loadingCredentials = true);
    try {
      if (widget.loadCredentials != null) {
        final rows = await widget.loadCredentials!();
        if (!mounted) return;
        setState(() => _credentials = rows);
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/educator/credentials'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الاعتمادات (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) {
        throw const FormatException('قائمة الاعتمادات المستلمة غير صحيحة.');
      }
      if (!mounted) return;
      setState(() {
        _credentials = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false);
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = error.toString().replaceFirst('Exception: ', '');
          _isError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingCredentials = false);
    }
  }

  Future<void> _submitCredential(String credentialId) async {
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/credentials/${Uri.encodeComponent(credentialId)}/submit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إرسال الاعتماد للمراجعة (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إرسال الاعتماد للمراجعة.';
        _isError = false;
      });
      await _loadCredentials();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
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
      final created = jsonDecode(utf8.decode(response.bodyBytes));
      final credentialId = created is Map ? created['id']?.toString() : null;
      var submitted = false;
      if (credentialId != null && credentialId.isNotEmpty) {
        final submitResponse = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/educator/credentials/${Uri.encodeComponent(credentialId)}/submit'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        submitted = submitResponse.statusCode == 200;
      }
      if (!mounted) return;
      setState(() {
        _message = submitted
            ? 'تم حفظ الاعتماد وإرساله إلى إدارة المنصة للمراجعة.'
            : 'تم حفظ الاعتماد، لكن تعذر إرساله للمراجعة الآن. حاول مجدداً لاحقاً.';
        _isError = !submitted;
        _storageKey = null;
        _fileName = null;
        _title.clear();
        _organization.clear();
        _country.clear();
      });
      await _loadCredentials();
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
            if (_checkingProfile)
              const Center(child: CircularProgressIndicator())
            else if (!_profileReady && _isError) ...[
              const Icon(Icons.error_outline, size: 42),
              const SizedBox(height: 8),
              Text(_message ?? 'تعذر التحقق من ملف المدرّس.', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _checkingProfile ? null : _checkProfile,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة التحقق'),
              ),
            ] else if (!_profileReady) ...[
              Text('إنشاء ملف المدرّس', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _profileFields(),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _creatingProfile ? null : _createProfile,
                child: Text(_creatingProfile ? 'جارٍ إنشاء الملف...' : 'إنشاء ملف المدرّس'),
              ),
            ] else ...[
              Text('بيانات ملف المدرّس', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _profileFields(),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _saving ? null : _saveAndSubmitProfile,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_outlined),
                label: Text(_saving ? 'جارٍ الحفظ والإرسال...' : 'حفظ الملف وإرساله للمراجعة'),
              ),
              const SizedBox(height: 20),
              Text('إضافة اعتماد مهني', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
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
              onChanged: !_profileReady || _saving || _uploading ? null : (value) {
                if (value != null) setState(() => _type = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'اسم الشهادة أو المؤهل',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
              controller: _organization,
              decoration: const InputDecoration(
                labelText: 'الجهة المانحة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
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
              onPressed: !_profileReady || _uploading || _saving ? null : _chooseAndUpload,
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
              onPressed: !_profileReady || _saving || _uploading ? null : _saveCredential,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الاعتماد'),
            ),
            ],
            if (_profileReady) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'اعتماداتي المسجلة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث القائمة',
                    onPressed: _loadingCredentials ? null : _loadCredentials,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_loadingCredentials)
                const Center(child: CircularProgressIndicator())
              else if (_credentials.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد اعتمادات مسجلة حتى الآن.'),
                  ),
                )
              else
                ..._credentials.map((credential) {
                  final status = credential['verificationStatus']?.toString() ?? 'unsubmitted';
                  final statusLabel = switch (status) {
                    'pending_review' => 'قيد المراجعة',
                    'verified' => 'تم التحقق',
                    'rejected' => 'مرفوض',
                    _ => 'مسودة غير مرسلة',
                  };
                  final statusColor = switch (status) {
                    'verified' => Colors.green,
                    'rejected' => Theme.of(context).colorScheme.error,
                    'pending_review' => Colors.orange,
                    _ => Theme.of(context).colorScheme.secondary,
                  };
                  final id = credential['id']?.toString() ?? '';
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.workspace_premium_outlined),
                      title: Text(credential['title']?.toString() ?? 'اعتماد مهني'),
                      subtitle: Text(
                        '${credential['issuingOrganization'] ?? ''}\\n$statusLabel',
                      ),
                      isThreeLine: true,
                      trailing: status == 'unsubmitted' && id.isNotEmpty
                          ? TextButton(
                              onPressed: _loadingCredentials || _saving
                                  ? null
                                  : () => _submitCredential(id),
                              child: const Text('إرسال للمراجعة'),
                            )
                          : Icon(Icons.circle, color: statusColor, size: 12),
                    ),
                  );
                }),
            ],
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
).hasMatch(country)) {
      return false;
    }
    final years = _experienceYears.text.trim();
    if (years.isEmpty) return true;
    final parsed = int.tryParse(years);
    return parsed != null && parsed >= 0 && parsed <= 80;
  }

  Map<String, dynamic> _profileRequestBody() => {
    'displayName': _profileName.text.trim(),
    'biography': _profileBio.text.trim(),
    'countryCode': _countryCode.text.trim().isEmpty ? null : _countryCode.text.trim().toUpperCase(),
    'timeZone': _timeZone.text.trim().isEmpty ? null : _timeZone.text.trim(),
    'experienceYears': _experienceYears.text.trim().isEmpty ? null : int.tryParse(_experienceYears.text.trim()),
    'languages': _selectedLanguages.toList()..sort(),
    'teachingModes': _selectedTeachingModes.toList()..sort(),
    'publicProfile': _publicProfile,
    'categoryCodes': _selectedCategoryCodes.toList()..sort(),
  };

  Future<void> _saveAndSubmitProfile() async {
    if (_saving) return;
    if (_profileName.text.trim().isEmpty) {
      setState(() { _message = 'أدخل الاسم المهني.'; _isError = true; });
      return;
    }
    if (!_profileSelectionsAreValid()) {
      setState(() {
        _message = 'اختر لغة تدريس واحدة ونمط تدريس واحداً ومجال اختصاص واحداً على الأقل.';
        _isError = true;
      });
      return;
    }
    if (!_profileMetadataIsValid()) {
      setState(() {
        _message = 'تحقق من رمز الدولة (حرفان) وعدد سنوات الخبرة (0–80).';
        _isError = true;
      });
      return;
    }
    setState(() { _saving = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final headers = {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final saveResponse = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: headers,
        body: jsonEncode(_profileRequestBody()),
      ).timeout(const Duration(seconds: 20));
      if (saveResponse.statusCode != 200) {
        final body = saveResponse.body.isEmpty ? {} : jsonDecode(utf8.decode(saveResponse.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر حفظ ملف المدرّس (HTTP ${saveResponse.statusCode}).');
      }
      final submitResponse = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile/submit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (submitResponse.statusCode != 200) {
        final body = submitResponse.body.isEmpty ? {} : jsonDecode(utf8.decode(submitResponse.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = code == 'profile_incomplete'
            ? 'أكمل الاسم ولغات التدريس وأنماط التدريس ومجال الاختصاص.'
            : 'تعذر إرسال الملف للمراجعة (HTTP ${submitResponse.statusCode}).';
        throw Exception(message);
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم حفظ ملف المدرّس وإرساله إلى إدارة المنصة للمراجعة.';
        _isError = false;
      });
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkProfile() async {
    if (mounted) setState(() {
      _checkingProfile = true;
      _message = null;
      _isError = false;
    });
    try {
      await _loadCategories();
      if (!mounted) return;
      if (widget.loadProfile != null) {
        final body = await widget.loadProfile!();
        if (!mounted) return;
        if (body == null) {
          setState(() => _checkingProfile = false);
          return;
        }
        setState(() {
          _profileReady = true;
          _profileName.text = body['displayName']?.toString() ?? '';
          _profileBio.text = body['biography']?.toString() ?? '';
          _countryCode.text = body['countryCode']?.toString() ?? '';
          _timeZone.text = body['timeZone']?.toString() ?? '';
          _experienceYears.text = body['experienceYears']?.toString() ?? '';
          _publicProfile = body['publicProfile'] == true;
          _selectedLanguages
            ..clear()
            ..addAll((body['languages'] is List ? (body['languages'] as List) : const []).whereType<String>());
          _selectedTeachingModes
            ..clear()
            ..addAll((body['teachingModes'] is List ? (body['teachingModes'] as List) : const []).whereType<String>());
          _selectedCategoryCodes
            ..clear()
            ..addAll((body['categories'] is List ? (body['categories'] as List) : const []).whereType<String>());
          _checkingProfile = false;
        });
        await _loadCredentials();
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is! Map) throw const FormatException('بيانات ملف المدرّس غير صحيحة.');
        if (mounted) setState(() {
          _profileReady = true;
          _profileName.text = body['displayName']?.toString() ?? '';
          _profileBio.text = body['biography']?.toString() ?? '';
          _countryCode.text = body['countryCode']?.toString() ?? '';
          _timeZone.text = body['timeZone']?.toString() ?? '';
          _experienceYears.text = body['experienceYears']?.toString() ?? '';
          _publicProfile = body['publicProfile'] == true;
          _selectedLanguages
            ..clear()
            ..addAll((body['languages'] is List ? (body['languages'] as List) : const []).whereType<String>());
          _selectedTeachingModes
            ..clear()
            ..addAll((body['teachingModes'] is List ? (body['teachingModes'] as List) : const []).whereType<String>());
          _selectedCategoryCodes
            ..clear()
            ..addAll((body['categories'] is List ? (body['categories'] as List) : const []).whereType<String>());
          _checkingProfile = false;
        });
        await _loadCredentials();
        return;
      }
      if (response.statusCode != 404) {
        throw Exception('تعذر التحقق من ملف المدرّس (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() => _checkingProfile = false);
    } catch (error) {
      if (mounted) setState(() {
        _checkingProfile = false;
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
  }

  Future<void> _createProfile() async {
    if (_creatingProfile || _profileName.text.trim().isEmpty) {
      setState(() { _message = 'أدخل اسم المدرّس أولاً.'; _isError = true; });
      return;
    }
    if (!_profileSelectionsAreValid()) {
      setState(() {
        _message = 'اختر لغة تدريس واحدة ونمط تدريس واحداً ومجال اختصاص واحداً على الأقل.';
        _isError = true;
      });
      return;
    }
    if (!_profileMetadataIsValid()) {
      setState(() {
        _message = 'تحقق من رمز الدولة (حرفان) وعدد سنوات الخبرة (0–80).';
        _isError = true;
      });
      return;
    }
    setState(() { _creatingProfile = true; _message = null; });
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(_profileRequestBody()),
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إنشاء ملف المدرّس (HTTP ${response.statusCode}).');
      }
      if (mounted) setState(() {
        _profileReady = true;
        _message = 'تم إنشاء ملف المدرّس. يمكنك الآن إضافة الاعتمادات.';
        _isError = false;
      });
      await _loadCredentials();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _creatingProfile = false);
    }
  }

  Future<void> _loadCredentials() async {
    if (_loadingCredentials || !_profileReady) return;
    setState(() => _loadingCredentials = true);
    try {
      if (widget.loadCredentials != null) {
        final rows = await widget.loadCredentials!();
        if (!mounted) return;
        setState(() => _credentials = rows);
        return;
      }
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.get(
        Uri.parse('$apiBaseUrl/api/v1/educator/credentials'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        throw Exception('تعذر تحميل الاعتمادات (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) {
        throw const FormatException('قائمة الاعتمادات المستلمة غير صحيحة.');
      }
      if (!mounted) return;
      setState(() {
        _credentials = decoded
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false);
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _message = error.toString().replaceFirst('Exception: ', '');
          _isError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingCredentials = false);
    }
  }

  Future<void> _submitCredential(String credentialId) async {
    try {
      final token = await _auth.ensureAccessToken();
      if (token == null || token.isEmpty) {
        throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
      }
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/educator/credentials/${Uri.encodeComponent(credentialId)}/submit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code ?? 'تعذر إرسال الاعتماد للمراجعة (HTTP ${response.statusCode}).');
      }
      if (!mounted) return;
      setState(() {
        _message = 'تم إرسال الاعتماد للمراجعة.';
        _isError = false;
      });
      await _loadCredentials();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _isError = true;
      });
    }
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
      final created = jsonDecode(utf8.decode(response.bodyBytes));
      final credentialId = created is Map ? created['id']?.toString() : null;
      var submitted = false;
      if (credentialId != null && credentialId.isNotEmpty) {
        final submitResponse = await http.post(
          Uri.parse('$apiBaseUrl/api/v1/educator/credentials/${Uri.encodeComponent(credentialId)}/submit'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 20));
        submitted = submitResponse.statusCode == 200;
      }
      if (!mounted) return;
      setState(() {
        _message = submitted
            ? 'تم حفظ الاعتماد وإرساله إلى إدارة المنصة للمراجعة.'
            : 'تم حفظ الاعتماد، لكن تعذر إرساله للمراجعة الآن. حاول مجدداً لاحقاً.';
        _isError = !submitted;
        _storageKey = null;
        _fileName = null;
        _title.clear();
        _organization.clear();
        _country.clear();
      });
      await _loadCredentials();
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
            if (_checkingProfile)
              const Center(child: CircularProgressIndicator())
            else if (!_profileReady && _isError) ...[
              const Icon(Icons.error_outline, size: 42),
              const SizedBox(height: 8),
              Text(_message ?? 'تعذر التحقق من ملف المدرّس.', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _checkingProfile ? null : _checkProfile,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة التحقق'),
              ),
            ] else if (!_profileReady) ...[
              Text('إنشاء ملف المدرّس', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _profileFields(),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _creatingProfile ? null : _createProfile,
                child: Text(_creatingProfile ? 'جارٍ إنشاء الملف...' : 'إنشاء ملف المدرّس'),
              ),
            ] else ...[
              Text('بيانات ملف المدرّس', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              _profileFields(),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _saving ? null : _saveAndSubmitProfile,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_outlined),
                label: Text(_saving ? 'جارٍ الحفظ والإرسال...' : 'حفظ الملف وإرساله للمراجعة'),
              ),
              const SizedBox(height: 20),
              Text('إضافة اعتماد مهني', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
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
              onChanged: !_profileReady || _saving || _uploading ? null : (value) {
                if (value != null) setState(() => _type = value);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
              controller: _title,
              decoration: const InputDecoration(
                labelText: 'اسم الشهادة أو المؤهل',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
              controller: _organization,
              decoration: const InputDecoration(
                labelText: 'الجهة المانحة',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              enabled: _profileReady,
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
              onPressed: !_profileReady || _uploading || _saving ? null : _chooseAndUpload,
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
              onPressed: !_profileReady || _saving || _uploading ? null : _saveCredential,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الاعتماد'),
            ),
            ],
            if (_profileReady) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'اعتماداتي المسجلة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث القائمة',
                    onPressed: _loadingCredentials ? null : _loadCredentials,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_loadingCredentials)
                const Center(child: CircularProgressIndicator())
              else if (_credentials.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد اعتمادات مسجلة حتى الآن.'),
                  ),
                )
              else
                ..._credentials.map((credential) {
                  final status = credential['verificationStatus']?.toString() ?? 'unsubmitted';
                  final statusLabel = switch (status) {
                    'pending_review' => 'قيد المراجعة',
                    'verified' => 'تم التحقق',
                    'rejected' => 'مرفوض',
                    _ => 'مسودة غير مرسلة',
                  };
                  final statusColor = switch (status) {
                    'verified' => Colors.green,
                    'rejected' => Theme.of(context).colorScheme.error,
                    'pending_review' => Colors.orange,
                    _ => Theme.of(context).colorScheme.secondary,
                  };
                  final id = credential['id']?.toString() ?? '';
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.workspace_premium_outlined),
                      title: Text(credential['title']?.toString() ?? 'اعتماد مهني'),
                      subtitle: Text(
                        '${credential['issuingOrganization'] ?? ''}\\n$statusLabel',
                      ),
                      isThreeLine: true,
                      trailing: status == 'unsubmitted' && id.isNotEmpty
                          ? TextButton(
                              onPressed: _loadingCredentials || _saving
                                  ? null
                                  : () => _submitCredential(id),
                              child: const Text('إرسال للمراجعة'),
                            )
                          : Icon(Icons.circle, color: statusColor, size: 12),
                    ),
                  );
                }),
            ],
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
