import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class EducatorProfilePage extends StatefulWidget {
  const EducatorProfilePage({super.key, required this.apiBaseUrl});

  final String apiBaseUrl;

  @override
  State<EducatorProfilePage> createState() => _EducatorProfilePageState();
}

class _EducatorProfilePageState extends State<EducatorProfilePage> {
  static const _storage = FlutterSecureStorage();
  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _country = TextEditingController();
  final _timeZone = TextEditingController();
  final _languages = TextEditingController(text: 'ar,en');
  final _modes = TextEditingController(text: 'self_paced,live');
  final _experience = TextEditingController();
  List<Map<String, dynamic>> _categories = [];
  final Set<String> _selectedCategories = {};
  bool _publicProfile = true;
  bool _loading = true;
  bool _saving = false;
  bool _submitting = false;
  String? _status;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _country.dispose();
    _timeZone.dispose();
    _languages.dispose();
    _modes.dispose();
    _experience.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _storage.read(key: 'access_token');
    if (token == null || token.isEmpty) {
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    return token;
  }

  List<String> _csv(String value) => value
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();

  String _localized(dynamic value) {
    if (value is String) return value;
    if (value is Map) {
      return value['ar']?.toString()
          ?? value['en']?.toString()
          ?? (value.values.isEmpty ? '' : value.values.first.toString())
          ?? '';
    }
    return value?.toString() ?? '';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _token();
      final response = await http.get(
        Uri.parse('${widget.apiBaseUrl}/api/v1/educator/profile'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 || decoded is! Map) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر تحميل ملف المدرّس (HTTP ${response.statusCode})');
      }
      final profile = decoded['profile'];
      final categories = (decoded['categories'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        if (profile is Map) {
          _name.text = profile['displayName']?.toString() ?? '';
          _bio.text = profile['biography']?.toString() ?? '';
          _country.text = profile['countryCode']?.toString() ?? '';
          _timeZone.text = profile['timeZone']?.toString() ?? '';
          _languages.text = (profile['languages'] as List? ?? const []).join(',');
          _modes.text = (profile['teachingModes'] as List? ?? const []).join(',');
          _experience.text = profile['experienceYears']?.toString() ?? '';
          _publicProfile = profile['publicProfile'] == true;
          _status = profile['status']?.toString();
          _selectedCategories
            ..clear()
            ..addAll((profile['categories'] as List? ?? const []).map((item) => item.toString()));
        } else {
          _status = null;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'اسم العرض مطلوب.');
      return;
    }
    final experience = int.tryParse(_experience.text.trim());
    if (_experience.text.trim().isNotEmpty && (experience == null || experience < 0 || experience > 80)) {
      setState(() => _error = 'سنوات الخبرة يجب أن تكون بين 0 و80.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.put(
        Uri.parse('${widget.apiBaseUrl}/api/v1/educator/profile'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'displayName': _name.text.trim(),
          'biography': _bio.text.trim(),
          'countryCode': _country.text.trim().isEmpty ? null : _country.text.trim().toUpperCase(),
          'timeZone': _timeZone.text.trim().isEmpty ? null : _timeZone.text.trim(),
          'languages': _csv(_languages.text),
          'teachingModes': _csv(_modes.text),
          'experienceYears': experience,
          'publicProfile': _publicProfile,
          'categories': _selectedCategories.toList(),
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر حفظ الملف (HTTP ${response.statusCode})');
      }
      if (!mounted) return;
      setState(() {
        _status = decoded is Map ? decoded['status']?.toString() : _status;
        _message = 'تم حفظ ملف المدرّس.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    await _save();
    if (!mounted || _error != null) return;
    setState(() {
      _submitting = true;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/educator/profile/submit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 20));
      final decoded = response.bodyBytes.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إرسال الملف للمراجعة.');
      }
      if (mounted) setState(() {
        _status = 'submitted';
        _message = 'تم إرسال الملف إلى الإدارة للمراجعة.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _field(TextEditingController controller, String label, {int lines = 1, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          maxLines: lines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('ملف المدرّس والمبدع'),
            actions: [
              IconButton(
                tooltip: 'تحديث',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.verified_user_outlined),
                        title: Text('حالة الملف: ${_status ?? 'مسودة جديدة'}'),
                        subtitle: const Text('احفظ بياناتك أولاً ثم أرسلها للمراجعة.'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _field(_name, 'الاسم الذي سيظهر للطلاب'),
                    _field(_bio, 'نبذة تعريفية', lines: 4),
                    _field(_country, 'رمز الدولة من حرفين', hint: 'SY'),
                    _field(_timeZone, 'المنطقة الزمنية', hint: 'Asia/Damascus'),
                    _field(_languages, 'اللغات التي تدرّس بها', hint: 'ar,en'),
                    _field(_modes, 'أنماط التدريس', hint: 'self_paced,live'),
                    _field(_experience, 'سنوات الخبرة'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('إظهار الملف للعامة'),
                      subtitle: const Text('يمكن للطلاب اكتشاف ملفك عند تفعيل هذا الخيار وبعد اعتماد الإدارة.'),
                      value: _publicProfile,
                      onChanged: (value) => setState(() => _publicProfile = value),
                    ),
                    const SizedBox(height: 12),
                    Text('مجالات التدريس', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (_categories.isEmpty)
                      const Text('لا توجد مجالات نشطة متاحة حالياً.')
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final category in _categories)
                            FilterChip(
                              label: Text(_localized(category['displayName']).isEmpty
                                  ? category['code'].toString()
                                  : _localized(category['displayName'])),
                              selected: _selectedCategories.contains(category['code']),
                              onSelected: (selected) => setState(() {
                                if (selected) {
                                  _selectedCategories.add(category['code'].toString());
                                } else {
                                  _selectedCategories.remove(category['code'].toString());
                                }
                              }),
                            ),
                        ],
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.primary)),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _saving || _submitting ? null : _save,
                      icon: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined),
                      label: const Text('حفظ الملف'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _saving || _submitting || _status == 'approved' ? null : _submit,
                      icon: _submitting ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_outlined),
                      label: const Text('إرسال الملف للمراجعة'),
                    ),
                  ],
                ),
        ),
      );
}
