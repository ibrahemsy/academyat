import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class EducatorWorkspacePage extends StatefulWidget {
  const EducatorWorkspacePage({required this.apiBaseUrl, super.key});

  final String apiBaseUrl;

  @override
  State<EducatorWorkspacePage> createState() => _EducatorWorkspacePageState();
}

class _EducatorWorkspacePageState extends State<EducatorWorkspacePage> {
  static const _storage = FlutterSecureStorage();
  static const _creatorTypeLabels = <String, String>{
    'independent_teacher': 'مدرّس مستقل',
    'professional_trainer': 'مدرّب مهني',
    'private_tutor': 'مدرّس خصوصي',
    'university_lecturer': 'محاضر جامعي',
    'youtube_educator': 'صانع محتوى تعليمي على YouTube',
  };
  final _displayName = TextEditingController();
  final _biography = TextEditingController();
  final _countryCode = TextEditingController();
  final _timeZone = TextEditingController();
  final _languages = TextEditingController(text: 'ar');
  final _teachingModes = TextEditingController(text: 'online');
  final _experienceYears = TextEditingController();
  final _slug = TextEditingController();
  final _channelId = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelUrl = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _publicProfile = true;
  String? _token;
  String? _error;
  String? _message;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _workspace;
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _channels = [];
  final Set<String> _selectedCategories = {};
  final Set<String> _creatorTypes = {'independent_teacher'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _displayName.dispose();
    _biography.dispose();
    _countryCode.dispose();
    _timeZone.dispose();
    _languages.dispose();
    _teachingModes.dispose();
    _experienceYears.dispose();
    _slug.dispose();
    _channelId.dispose();
    _channelTitle.dispose();
    _channelUrl.dispose();
    super.dispose();
  }

  String get _baseUrl => widget.apiBaseUrl.replaceFirst(RegExp(r'/+$'), '');

  Future<http.Response> _get(String path) async {
    final response = await http.get(
      Uri.parse('$_baseUrl$path'),
      headers: {'Authorization': 'Bearer $_token'},
    ).timeout(const Duration(seconds: 15));
    return response;
  }

  Future<http.Response> _post(String path, Map<String, dynamic> body) async {
    final response = await http.post(
      Uri.parse('$_baseUrl$path'),
      headers: {
        'Authorization': 'Bearer $_token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 20));
    return response;
  }

  Map<String, dynamic> _objectBody(http.Response response) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) {
      throw const FormatException('استجابة الخادم ليست كائناً صالحاً.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  List<Map<String, dynamic>> _listBody(http.Response response) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) {
      throw const FormatException('استجابة الخادم ليست قائمة صالحة.');
    }
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item)).toList();
  }

  String _serverError(http.Response response) {
    try {
      final body = _objectBody(response);
      return (body['code'] ?? body['title'] ?? body['detail'] ?? 'HTTP ${response.statusCode}').toString();
    } catch (_) {
      return 'HTTP ${response.statusCode}';
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      _token = await _storage.read(key: 'access_token');
      if (_token == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }

      final profileResponse = await _get('/api/v1/educator/profile');
      if (profileResponse.statusCode == 200) {
        _profile = _objectBody(profileResponse);
        _displayName.text = _profile?['displayName']?.toString() ?? '';
        _biography.text = _profile?['biography']?.toString() ?? '';
        _countryCode.text = _profile?['countryCode']?.toString() ?? '';
        _timeZone.text = _profile?['timeZone']?.toString() ?? '';
        _languages.text = ((_profile?['languages'] as List?) ?? const []).join(', ');
        _teachingModes.text = ((_profile?['teachingModes'] as List?) ?? const []).join(', ');
        _experienceYears.text = _profile?['experienceYears']?.toString() ?? '';
        _publicProfile = _profile?['publicProfile'] == true;
        _selectedCategories
          ..clear()
          ..addAll(((_profile?['categories'] as List?) ?? const []).map((e) => e.toString()));
      } else if (profileResponse.statusCode == 404) {
        _profile = null;
      } else {
        throw Exception(_serverError(profileResponse));
      }

      final categoriesResponse = await _get('/api/v1/educator/categories');
      if (categoriesResponse.statusCode == 200) {
        _categories = _listBody(categoriesResponse);
      } else {
        throw Exception(_serverError(categoriesResponse));
      }

      final workspaceResponse = await _get('/api/v1/creator/workspace');
      if (workspaceResponse.statusCode == 200) {
        _workspace = _objectBody(workspaceResponse);
        _slug.text = _workspace?['publicSlug']?.toString() ?? '';
        _creatorTypes
          ..clear()
          ..addAll(((_workspace?['creatorTypes'] as List?) ?? const []).map((e) => e.toString()));
      } else if (workspaceResponse.statusCode == 404) {
        _workspace = null;
      } else {
        throw Exception(_serverError(workspaceResponse));
      }

      final channelsResponse = await _get('/api/v1/creator/channels');
      if (channelsResponse.statusCode == 200) {
        _channels = _listBody(channelsResponse);
      } else {
        throw Exception(_serverError(channelsResponse));
      }
    } catch (error) {
      _error = error.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<String> _csv(String value) => value
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _saveProfile() async {
    if (_displayName.text.trim().isEmpty) {
      setState(() => _message = 'يرجى إدخال الاسم المعروض.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final experience = int.tryParse(_experienceYears.text.trim());
      final response = await _post('/api/v1/educator/profile', {
        'displayName': _displayName.text.trim(),
        'biography': _biography.text.trim(),
        'countryCode': _countryCode.text.trim().isEmpty ? null : _countryCode.text.trim().toUpperCase(),
        'timeZone': _timeZone.text.trim().isEmpty ? null : _timeZone.text.trim(),
        'languages': _csv(_languages.text),
        'teachingModes': _csv(_teachingModes.text),
        'experienceYears': experience,
        'publicProfile': _publicProfile,
        'categoryCodes': _selectedCategories.toList(),
      });
      if (response.statusCode != 200) throw Exception(_serverError(response));
      _profile = _objectBody(response);
      setState(() => _message = 'تم حفظ الملف التعريفي بنجاح.');
    } catch (error) {
      setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitProfile() async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final response = await _post('/api/v1/educator/profile/submit', const {});
      if (response.statusCode != 200) throw Exception(_serverError(response));
      await _load();
      if (mounted) setState(() => _message = 'تم إرسال الملف للمراجعة.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createWorkspace() async {
    final slug = _slug.text.trim().toLowerCase();
    final validSlug = RegExp(r'^[a-z0-9][a-z0-9-]{1,62}[a-z0-9]$').hasMatch(slug);
    if (!validSlug || _creatorTypes.isEmpty) {
      setState(() => _message = 'أدخل رابطاً عاماً صالحاً واختر نوع منشئ واحداً على الأقل.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final response = await _post('/api/v1/creator/workspace', {
        'publicSlug': slug,
        'creatorTypes': _creatorTypes.toList(),
      });
      if (response.statusCode != 201) throw Exception(_serverError(response));
      _workspace = _objectBody(response);
      setState(() => _message = 'تم إنشاء مساحة المنشئ وإرسالها للمراجعة.');
    } catch (error) {
      setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _linkYouTubeChannel() async {
    if (_channelId.text.trim().isEmpty || _channelTitle.text.trim().isEmpty || _channelUrl.text.trim().isEmpty) {
      setState(() => _message = 'أكمل معرّف القناة واسمها ورابطها.');
      return;
    }
    final uri = Uri.tryParse(_channelUrl.text.trim());
    if (uri == null || uri.scheme != 'https' || !['youtube.com', 'www.youtube.com', 'm.youtube.com'].contains(uri.host.toLowerCase())) {
      setState(() => _message = 'أدخل رابط قناة YouTube صحيحاً يبدأ بـ HTTPS.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final response = await _post('/api/v1/creator/channels/youtube', {
        'externalChannelId': _channelId.text.trim(),
        'channelTitle': _channelTitle.text.trim(),
        'channelUrl': uri.toString(),
      });
      if (response.statusCode != 201) throw Exception(_serverError(response));
      _channelId.clear();
      _channelTitle.clear();
      _channelUrl.clear();
      await _load();
      if (mounted) setState(() => _message = 'تم ربط القناة. لا يعني ذلك التحقق من ملكيتها بعد.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _localized(Object? value) {
    if (value is Map) {
      return value['ar']?.toString() ?? value['en']?.toString() ?? '';
    }
    return value?.toString() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة المدرّس وصانع المحتوى'),
          actions: [
            IconButton(onPressed: _loading ? null : _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _token == null
                ? _signedOut(context)
                : _error != null
                    ? _loadError(context)
                    : _content(context),
      ),
    );
  }

  Widget _signedOut(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock_outline, size: 48),
          const SizedBox(height: 12),
          Text('سجّل الدخول أولاً', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('تحتاج إلى حساب أكاديميات للوصول إلى مساحة المدرّس وصانع المحتوى.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('العودة إلى الصفحة الرئيسية')),
        ]),
      ),
    ),
  );

  Widget _loadError(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_outlined, size: 44),
        const SizedBox(height: 12),
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
      ]),
    ),
  );

  Widget _content(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      if (_message != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(_message!),
          ),
        ),
      _statusCard(context),
      const SizedBox(height: 16),
      _profileSection(context),
      const SizedBox(height: 16),
      if (_profile != null) _workspaceSection(context),
      if (_workspace != null) ...[
        const SizedBox(height: 16),
        _youtubeSection(context),
      ],
    ],
  );

  Widget _statusCard(BuildContext context) {
    final profileStatus = _profile?['status']?.toString() ?? 'not_created';
    final workspaceStatus = _workspace?['status']?.toString() ?? 'not_created';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('حالة حساب المدرّس', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('الملف التعريفي: ${_statusLabel(profileStatus)}'),
          Text('مساحة المنشئ: ${_statusLabel(workspaceStatus)}'),
          const SizedBox(height: 6),
          const Text('إنشاء الملف أو المساحة لا يمنح اعتماداً تلقائياً؛ تظل صلاحية النشر مرتبطة بمراجعة الإدارة.'),
        ]),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'draft' => 'مسودة',
    'submitted' => 'مرسل للمراجعة',
    'pending_review' => 'بانتظار مراجعة الإدارة',
    'active' => 'نشط',
    'suspended' => 'موقوف',
    'closed' => 'مغلق',
    'not_created' => 'غير منشأ',
    _ => status,
  };

  Widget _profileSection(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('الملف التعريفي للمدرّس', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(controller: _displayName, decoration: const InputDecoration(labelText: 'الاسم المعروض *')),
        const SizedBox(height: 10),
        TextField(controller: _biography, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'نبذة تعريفية')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _countryCode, maxLength: 2, decoration: const InputDecoration(labelText: 'رمز الدولة (مثلاً GB)'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _timeZone, decoration: const InputDecoration(labelText: 'المنطقة الزمنية'))),
        ]),
        TextField(controller: _languages, decoration: const InputDecoration(labelText: 'اللغات (افصل بينها بفاصلة)', hintText: 'ar, en, tr')),
        const SizedBox(height: 10),
        TextField(controller: _teachingModes, decoration: const InputDecoration(labelText: 'أنماط التدريس', hintText: 'online, in_person')),
        const SizedBox(height: 10),
        TextField(controller: _experienceYears, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سنوات الخبرة')),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _publicProfile,
          onChanged: (value) => setState(() => _publicProfile = value),
          title: const Text('إظهار الملف التعريفي للعامة'),
        ),
        const SizedBox(height: 8),
        Text('مجالات التدريس', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_categories.isEmpty)
          const Text('لا توجد فئات متاحة حالياً من الخادم.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _categories.map((category) {
              final code = category['code']?.toString() ?? '';
              final selected = _selectedCategories.contains(code);
              return FilterChip(
                label: Text(_localized(category['displayName']).isEmpty ? code : _localized(category['displayName'])),
                selected: selected,
                onSelected: (value) => setState(() {
                  if (value) {
                    _selectedCategories.add(code);
                  } else {
                    _selectedCategories.remove(code);
                  }
                }),
              );
            }).toList(),
          ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _saving ? null : _saveProfile,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ الملف'),
          ),
          OutlinedButton.icon(
            onPressed: _saving || _profile == null ? null : _submitProfile,
            icon: const Icon(Icons.send_outlined),
            label: const Text('إرسال للمراجعة'),
          ),
        ]),
      ]),
    ),
  );

  Widget _workspaceSection(BuildContext context) {
    if (_workspace != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مساحة المنشئ', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            SelectableText('المعرّف العام: ${_workspace?['publicSlug'] ?? ''}'),
            Text('الحالة: ${_statusLabel(_workspace?['status']?.toString() ?? '')}'),
            Text('الأنواع: ${((_workspace?['creatorTypes'] as List?) ?? const []).join('، ')}'),
            const SizedBox(height: 6),
            const Text('سيُستخدم هذا المعرّف في صفحة المنشئ العامة بعد استكمال واجهتها واعتماد المساحة.'),
          ]),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('إنشاء مساحة منشئ مستقلة', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('يمكنك إنشاء مساحة مستقلة دون الانتساب إلى مدرسة أو جامعة. اختر نوع نشاطك وحدد رابطاً عاماً فريداً.'),
          const SizedBox(height: 12),
          TextField(
            controller: _slug,
            decoration: const InputDecoration(labelText: 'المعرّف العام (بالأحرف اللاتينية)', hintText: 'my-academy'),
          ),
          const SizedBox(height: 12),
          for (final type in _creatorTypeLabels.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(type.key),
              onChanged: (value) => setState(() {
                if (value == true) {
                  _creatorTypes.add(type.key);
                } else {
                  _creatorTypes.remove(type.key);
                }
              }),
              title: Text(type.value),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _createWorkspace,
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('إنشاء مساحة المنشئ'),
          ),
        ]),
      ),
    );
  }

  Widget _youtubeSection(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('قنوات YouTube التعليمية', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('يمكن ربط قناة تعليمية الآن. هذا الربط يسجل بيانات القناة فقط ولا يثبت الملكية أو يستورد قوائم التشغيل تلقائياً.'),
        const SizedBox(height: 12),
        if (_channels.isNotEmpty)
          for (final channel in _channels)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.video_library_outlined),
              title: Text(channel['channelTitle']?.toString() ?? 'YouTube'),
              subtitle: Text(channel['verificationStatus']?.toString() ?? 'unverified'),
            ),
        TextField(controller: _channelId, decoration: const InputDecoration(labelText: 'معرّف القناة (Channel ID)')),
        const SizedBox(height: 8),
        TextField(controller: _channelTitle, decoration: const InputDecoration(labelText: 'اسم القناة')),
        const SizedBox(height: 8),
        TextField(controller: _channelUrl, decoration: const InputDecoration(labelText: 'رابط القناة')),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _saving ? null : _linkYouTubeChannel,
          icon: const Icon(Icons.link),
          label: const Text('ربط القناة'),
        ),
      ]),
    ),
  );
}
).hasMatch(slug);
    if (!validSlug || _creatorTypes.isEmpty) {
      setState(() => _message = 'أدخل رابطاً عاماً صالحاً واختر نوع منشئ واحداً على الأقل.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final response = await _post('/api/v1/creator/workspace', {
        'publicSlug': slug,
        'creatorTypes': _creatorTypes.toList(),
      });
      if (response.statusCode != 201) throw Exception(_serverError(response));
      _workspace = _objectBody(response);
      setState(() => _message = 'تم إنشاء مساحة المنشئ وإرسالها للمراجعة.');
    } catch (error) {
      setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _linkYouTubeChannel() async {
    if (_channelId.text.trim().isEmpty || _channelTitle.text.trim().isEmpty || _channelUrl.text.trim().isEmpty) {
      setState(() => _message = 'أكمل معرّف القناة واسمها ورابطها.');
      return;
    }
    final uri = Uri.tryParse(_channelUrl.text.trim());
    if (uri == null || uri.scheme != 'https' || !['youtube.com', 'www.youtube.com', 'm.youtube.com'].contains(uri.host.toLowerCase())) {
      setState(() => _message = 'أدخل رابط قناة YouTube صحيحاً يبدأ بـ HTTPS.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final response = await _post('/api/v1/creator/channels/youtube', {
        'externalChannelId': _channelId.text.trim(),
        'channelTitle': _channelTitle.text.trim(),
        'channelUrl': uri.toString(),
      });
      if (response.statusCode != 201) throw Exception(_serverError(response));
      _channelId.clear();
      _channelTitle.clear();
      _channelUrl.clear();
      await _load();
      if (mounted) setState(() => _message = 'تم ربط القناة. لا يعني ذلك التحقق من ملكيتها بعد.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _localized(Object? value) {
    if (value is Map) {
      return value['ar']?.toString() ?? value['en']?.toString() ?? '';
    }
    return value?.toString() ?? '';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة المدرّس وصانع المحتوى'),
          actions: [
            IconButton(onPressed: _loading ? null : _load, tooltip: 'تحديث', icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _token == null
                ? _signedOut(context)
                : _error != null
                    ? _loadError(context)
                    : _content(context),
      ),
    );
  }

  Widget _signedOut(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock_outline, size: 48),
          const SizedBox(height: 12),
          Text('سجّل الدخول أولاً', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('تحتاج إلى حساب أكاديميات للوصول إلى مساحة المدرّس وصانع المحتوى.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('العودة إلى الصفحة الرئيسية')),
        ]),
      ),
    ),
  );

  Widget _loadError(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_outlined, size: 44),
        const SizedBox(height: 12),
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
      ]),
    ),
  );

  Widget _content(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      _statusCard(context),
      const SizedBox(height: 16),
      _profileSection(context),
      const SizedBox(height: 16),
      if (_profile != null) _workspaceSection(context),
      if (_workspace != null) ...[
        const SizedBox(height: 16),
        _youtubeSection(context),
      ],
    ],
  );

  Widget _statusCard(BuildContext context) {
    final profileStatus = _profile?['status']?.toString() ?? 'not_created';
    final workspaceStatus = _workspace?['status']?.toString() ?? 'not_created';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('حالة حساب المدرّس', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('الملف التعريفي: ${_statusLabel(profileStatus)}'),
          Text('مساحة المنشئ: ${_statusLabel(workspaceStatus)}'),
          const SizedBox(height: 6),
          const Text('إنشاء الملف أو المساحة لا يمنح اعتماداً تلقائياً؛ تظل صلاحية النشر مرتبطة بمراجعة الإدارة.'),
        ]),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'draft' => 'مسودة',
    'submitted' => 'مرسل للمراجعة',
    'pending_review' => 'بانتظار مراجعة الإدارة',
    'active' => 'نشط',
    'suspended' => 'موقوف',
    'closed' => 'مغلق',
    'not_created' => 'غير منشأ',
    _ => status,
  };

  Widget _profileSection(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('الملف التعريفي للمدرّس', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        TextField(controller: _displayName, decoration: const InputDecoration(labelText: 'الاسم المعروض *')),
        const SizedBox(height: 10),
        TextField(controller: _biography, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'نبذة تعريفية')),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _countryCode, maxLength: 2, decoration: const InputDecoration(labelText: 'رمز الدولة (مثلاً GB)'))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _timeZone, decoration: const InputDecoration(labelText: 'المنطقة الزمنية'))),
        ]),
        TextField(controller: _languages, decoration: const InputDecoration(labelText: 'اللغات (افصل بينها بفاصلة)', hintText: 'ar, en, tr')),
        const SizedBox(height: 10),
        TextField(controller: _teachingModes, decoration: const InputDecoration(labelText: 'أنماط التدريس', hintText: 'online, in_person')),
        const SizedBox(height: 10),
        TextField(controller: _experienceYears, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'سنوات الخبرة')),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _publicProfile,
          onChanged: (value) => setState(() => _publicProfile = value),
          title: const Text('إظهار الملف التعريفي للعامة'),
        ),
        const SizedBox(height: 8),
        Text('مجالات التدريس', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (_categories.isEmpty)
          const Text('لا توجد فئات متاحة حالياً من الخادم.')
        else
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _categories.map((category) {
              final code = category['code']?.toString() ?? '';
              final selected = _selectedCategories.contains(code);
              return FilterChip(
                label: Text(_localized(category['displayName']).isEmpty ? code : _localized(category['displayName'])),
                selected: selected,
                onSelected: (value) => setState(() {
                  if (value) {
                    _selectedCategories.add(code);
                  } else {
                    _selectedCategories.remove(code);
                  }
                }),
              );
            }).toList(),
          ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _saving ? null : _saveProfile,
            icon: const Icon(Icons.save_outlined),
            label: const Text('حفظ الملف'),
          ),
          OutlinedButton.icon(
            onPressed: _saving || _profile == null ? null : _submitProfile,
            icon: const Icon(Icons.send_outlined),
            label: const Text('إرسال للمراجعة'),
          ),
        ]),
      ]),
    ),
  );

  Widget _workspaceSection(BuildContext context) {
    if (_workspace != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('مساحة المنشئ', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            SelectableText('الرابط العام: /creator/${_workspace?['publicSlug'] ?? ''}'),
            Text('الحالة: ${_statusLabel(_workspace?['status']?.toString() ?? '')}'),
            Text('الأنواع: ${((_workspace?['creatorTypes'] as List?) ?? const []).join('، ')}'),
          ]),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('إنشاء مساحة منشئ مستقلة', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('يمكنك إنشاء مساحة مستقلة دون الانتساب إلى مدرسة أو جامعة. اختر نوع نشاطك وحدد رابطاً عاماً فريداً.'),
          const SizedBox(height: 12),
          TextField(
            controller: _slug,
            decoration: const InputDecoration(labelText: 'الرابط العام', prefixText: 'academiyat.example/creator/'),
          ),
          const SizedBox(height: 12),
          for (final type in const {
            'independent_teacher': 'مدرّس مستقل',
            'professional_trainer': 'مدرّب مهني',
            'private_tutor': 'مدرّس خصوصي',
            'university_lecturer': 'محاضر جامعي',
            'youtube_educator': 'صانع محتوى تعليمي على YouTube',
          }.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _creatorTypes.contains(type.key),
              onChanged: (value) => setState(() {
                if (value == true) {
                  _creatorTypes.add(type.key);
                } else {
                  _creatorTypes.remove(type.key);
                }
              }),
              title: Text(type.value),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _saving ? null : _createWorkspace,
            icon: const Icon(Icons.storefront_outlined),
            label: const Text('إنشاء مساحة المنشئ'),
          ),
        ]),
      ),
    );
  }

  Widget _youtubeSection(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('قنوات YouTube التعليمية', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('يمكن ربط قناة تعليمية الآن. هذا الربط يسجل بيانات القناة فقط ولا يثبت الملكية أو يستورد قوائم التشغيل تلقائياً.'),
        const SizedBox(height: 12),
        if (_channels.isNotEmpty)
          for (final channel in _channels)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.video_library_outlined),
              title: Text(channel['channelTitle']?.toString() ?? 'YouTube'),
              subtitle: Text(channel['verificationStatus']?.toString() ?? 'unverified'),
            ),
        TextField(controller: _channelId, decoration: const InputDecoration(labelText: 'معرّف القناة (Channel ID)')),
        const SizedBox(height: 8),
        TextField(controller: _channelTitle, decoration: const InputDecoration(labelText: 'اسم القناة')),
        const SizedBox(height: 8),
        TextField(controller: _channelUrl, decoration: const InputDecoration(labelText: 'رابط القناة')),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _saving ? null : _linkYouTubeChannel,
          icon: const Icon(Icons.link),
          label: const Text('ربط القناة'),
        ),
      ]),
    ),
  );
}
