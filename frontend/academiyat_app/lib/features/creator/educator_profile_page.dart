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
  final _publicSlug = TextEditingController();
  final _channelId = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelUrl = TextEditingController();
  List<Map<String, dynamic>> _channels = [];
  bool _linkingChannel = false;
  final Set<String> _creatorTypes = {'independent_teacher'};
  String? _workspaceStatus;
  bool _creatingWorkspace = false;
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
    _publicSlug.dispose();
    _channelId.dispose();
    _channelTitle.dispose();
    _channelUrl.dispose();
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
      String? workspaceStatus;
      String? workspaceSlug;
      try {
        final workspaceResponse = await http.get(
          Uri.parse('${widget.apiBaseUrl}/api/v1/creator/workspace'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));
        if (workspaceResponse.statusCode == 200) {
          final workspace = jsonDecode(utf8.decode(workspaceResponse.bodyBytes));
          if (workspace is Map) {
            workspaceStatus = workspace['status']?.toString();
            workspaceSlug = workspace['publicSlug']?.toString();
            _creatorTypes
              ..clear()
              ..addAll((workspace['creatorTypes'] as List? ?? const []).map((item) => item.toString()));
          }
        }
      } catch (_) {
        // The educator profile remains usable if workspace lookup is temporarily unavailable.
      }
      List<Map<String, dynamic>> channels = [];
      if (workspaceStatus != null) {
        try {
          final channelResponse = await http.get(
            Uri.parse('${widget.apiBaseUrl}/api/v1/creator/channels'),
            headers: {'Authorization': 'Bearer $token'},
          ).timeout(const Duration(seconds: 15));
          if (channelResponse.statusCode == 200) {
            final channelBody = jsonDecode(utf8.decode(channelResponse.bodyBytes));
            final channelRows = channelBody is Map ? channelBody['channels'] as List? ?? const [] : const [];
            channels = channelRows
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          }
        } catch (_) {
          // Channel linking can be retried without blocking profile editing.
        }
      }
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _workspaceStatus = workspaceStatus;
        if (workspaceSlug != null) _publicSlug.text = workspaceSlug;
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

  Future<void> _createWorkspace() async {
    if (_creatingWorkspace) return;
    final slug = _publicSlug.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]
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
                    const SizedBox(height: 20),
                    Text('مساحة المبدع المستقل', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('حالة مساحة المبدع: ${_workspaceStatus ?? 'لم يتم إنشاؤها'}'),
                            if (_workspaceStatus == null) ...[
                              const SizedBox(height: 10),
                              _field(_publicSlug, 'الرابط المختصر لصفحتك', hint: 'your-name'),
                              const Text('نوع حساب المبدع'),
                              const SizedBox(height: 8),
                              for (final option in const [
                                ('independent_teacher', 'مدرّس مستقل'),
                                ('professional_trainer', 'مدرّب محترف'),
                                ('private_tutor', 'مدرّس خصوصي'),
                                ('university_lecturer', 'محاضر جامعي'),
                                ('youtube_educator', 'صانع محتوى تعليمي'),
                              ])
                                CheckboxListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(option.$2),
                                  value: _creatorTypes.contains(option.$1),
                                  onChanged: (checked) => setState(() {
                                    if (checked == true) {
                                      _creatorTypes.add(option.$1);
                                    } else {
                                      _creatorTypes.remove(option.$1);
                                    }
                                  }),
                                ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: _creatingWorkspace || _saving ? null : _createWorkspace,
                                icon: _creatingWorkspace
                                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.storefront_outlined),
                                label: const Text('إنشاء مساحة المبدع'),
                              ),
                            ] else
                              const Text('تم تسجيل مساحة المبدع. ستتمكن من استخدامها وفق حالة اعتماد الإدارة.'),
                          ],
                        ),
                      ),
                    ),
                    if (_workspaceStatus != null) ...[
                      const SizedBox(height: 18),
                      Text('قنوات المحتوى المرتبطة', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (_channels.isEmpty)
                        const Text('لم يتم ربط قنوات خارجية بعد.')
                      else
                        for (final channel in _channels)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.play_circle_outline),
                              title: Text(channel['channelTitle']?.toString() ?? 'قناة تعليمية'),
                              subtitle: Text('${channel['verificationStatus'] ?? 'pending'} • ${channel['channelUrl'] ?? ''}'),
                            ),
                          ),
                      const SizedBox(height: 8),
                      _field(_channelId, 'معرّف قناة YouTube'),
                      _field(_channelTitle, 'اسم القناة'),
                      _field(_channelUrl, 'رابط القناة', hint: 'https://www.youtube.com/@channel'),
                      OutlinedButton.icon(
                        onPressed: _linkingChannel ? null : _linkChannel,
                        icon: _linkingChannel
                            ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.add_link),
                        label: const Text('ربط قناة YouTube'),
                      ),
                    ],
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
).hasMatch(slug)) {
      setState(() => _error = 'الرابط المختصر يجب أن يتكون من 3 إلى 64 حرفاً أو رقماً أو شرطة.');
      return;
    }
    if (_creatorTypes.isEmpty) {
      setState(() => _error = 'اختر نوعاً واحداً على الأقل من أنواع المبدعين.');
      return;
    }
    setState(() {
      _creatingWorkspace = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/workspace'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'publicSlug': slug, 'creatorTypes': _creatorTypes.toList()}),
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر إنشاء مساحة المبدع (HTTP ${response.statusCode})');
      }
      if (mounted) setState(() {
        _workspaceStatus = decoded is Map ? decoded['status']?.toString() : 'pending_review';
        _message = 'تم إنشاء مساحة المبدع وإرسالها إلى الإدارة للمراجعة.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _creatingWorkspace = false);
    }
  }

  Future<void> _linkChannel() async {
    if (_linkingChannel) return;
    setState(() {
      _linkingChannel = true;
      _error = null;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('${widget.apiBaseUrl}/api/v1/creator/channels'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'externalChannelId': _channelId.text.trim(),
          'channelTitle': _channelTitle.text.trim(),
          'channelUrl': _channelUrl.text.trim(),
        }),
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 201) {
        final code = decoded is Map ? decoded['code'] ?? decoded['title'] : null;
        throw Exception(code?.toString() ?? 'تعذر ربط القناة (HTTP ${response.statusCode})');
      }
      _channelId.clear();
      _channelTitle.clear();
      _channelUrl.clear();
      if (mounted) setState(() => _message = 'تم تسجيل القناة بانتظار التحقق.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _linkingChannel = false);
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
