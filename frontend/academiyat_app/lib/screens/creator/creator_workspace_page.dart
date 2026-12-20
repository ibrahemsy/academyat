import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../core/api_config.dart';
import '../../services/auth_service.dart';
import '../auth/auth_page.dart';
import 'creator_finance_page.dart';

typedef CreatorWorkspaceLoader = Future<Map<String, dynamic>?> Function();
typedef CreatorChannelsLoader = Future<List<Map<String, dynamic>>> Function();

class CreatorWorkspacePage extends StatefulWidget {
  const CreatorWorkspacePage({this.loadWorkspace, this.loadChannels, super.key});

  final CreatorWorkspaceLoader? loadWorkspace;
  final CreatorChannelsLoader? loadChannels;

  @override
  State<CreatorWorkspacePage> createState() => _CreatorWorkspacePageState();
}

class _CreatorWorkspacePageState extends State<CreatorWorkspacePage> {
  final _auth = AuthService();
  final _slug = TextEditingController();
  final _channelId = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelUrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _linking = false;
  String? _message;
  bool _messageIsError = false;
  Map<String, dynamic>? _workspace;
  List<Map<String, dynamic>> _channels = [];
  final Set<String> _creatorTypes = {'independent_teacher'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _slug.dispose();
    _channelId.dispose();
    _channelTitle.dispose();
    _channelUrl.dispose();
    super.dispose();
  }

  Future<String> _token() async {
    final token = await _auth.ensureAccessToken();
    if (token == null || token.isEmpty) throw Exception('سجّل الدخول أولاً.');
    return token;
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      late final Map<String, dynamic>? workspace;
      late final List<Map<String, dynamic>> channels;
      if (widget.loadWorkspace != null && widget.loadChannels != null) {
        workspace = await widget.loadWorkspace!();
        channels = workspace == null ? <Map<String, dynamic>>[] : await widget.loadChannels!();
      } else {
        final token = await _token();
        final response = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/creator/workspace'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));
        if (response.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (response.statusCode == 404) {
          if (!mounted) return;
          setState(() {
            _workspace = null;
            _channels = [];
            _loading = false;
          });
          return;
        }
        if (response.statusCode != 200) {
          throw Exception('تعذر تحميل مساحة المنشئ (HTTP ${response.statusCode}).');
        }
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! Map) throw const FormatException('بيانات مساحة المنشئ غير صحيحة.');
        workspace = Map<String, dynamic>.from(decoded);
        final channelsResponse = await http.get(
          Uri.parse('$apiBaseUrl/api/v1/creator/channels'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 15));
        if (channelsResponse.statusCode == 401) {
          await _auth.clearToken();
          throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
        }
        if (channelsResponse.statusCode != 200) {
          throw Exception('تعذر تحميل القنوات المرتبطة (HTTP ${channelsResponse.statusCode}).');
        }
        final channelsDecoded = jsonDecode(utf8.decode(channelsResponse.bodyBytes));
        if (channelsDecoded is! List) throw const FormatException('صيغة القنوات المرتبطة غير صحيحة.');
        channels = channelsDecoded.whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item)).toList(growable: false);
      }
      if (!mounted) return;
      setState(() {
        _workspace = workspace;
        _slug.text = workspace?['publicSlug']?.toString() ?? '';
        _channels = channels;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    if (_saving) return;
    final slug = _slug.text.trim();
    if (!RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(slug)) {
      setState(() {
        _message = 'استخدم أحرفاً إنجليزية صغيرة وأرقاماً وشرطات بين الكلمات.';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final token = await _token();
      if (_creatorTypes.isEmpty) throw Exception('اختر مجالاً واحداً على الأقل.');
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/workspace'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        // The API DTO is CreateCreatorWorkspaceRequest(PublicSlug, CreatorTypes).
        body: jsonEncode({'publicSlug': slug, 'creatorTypes': _creatorTypes.toList()}),
      ).timeout(const Duration(seconds: 15));
      final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode != 200 && response.statusCode != 201) {
        final code = body is Map ? body['code']?.toString() : null;
        final msg = switch (code) {
          'workspace_already_exists' => 'لديك مساحة منشئ بالفعل.',
          'invalid_slug_format' => 'صيغة اسم الصفحة غير صحيحة.',
          'slug_or_workspace_conflict' => 'اسم الصفحة مستخدم مسبقاً.',
          _ => (body is Map ? body['message'] ?? body['title'] : null)?.toString()
              ?? 'تعذر إنشاء المساحة (HTTP ${response.statusCode}).',
        };
        throw Exception(msg);
      }
      if (mounted) {
        setState(() {
          _message = 'تم إنشاء مساحة المنشئ.';
          _messageIsError = false;
        });
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resubmit() async {
    if (_saving) return;
    setState(() { _saving = true; _message = null; _messageIsError = false; });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/workspace/resubmit'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        throw Exception(code == 'workspace_not_resubmittable'
            ? 'لا يمكن إعادة تقديم الطلب في حالته الحالية.'
            : 'تعذرت إعادة تقديم الطلب (HTTP ' + response.statusCode.toString() + ').');
      }
      if (mounted) setState(() { _message = 'أُعيد تقديم طلبك للمراجعة.'; _messageIsError = false; });
      await _load();
    } catch (error) {
      if (mounted) setState(() { _message = error.toString().replaceFirst('Exception: ', ''); _messageIsError = true; });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _workspaceStatusLabel(dynamic value) {
    return switch (value?.toString()) {
      'draft' => 'مسودة',
      'pending_review' || 'submitted' => 'بانتظار مراجعة الإدارة',
      'approved' || 'active' => 'مفعّلة',
      'rejected' => 'تحتاج إلى تعديل وإعادة تقديم',
      'suspended' => 'موقوفة',
      _ => 'غير محددة',
    };
  }

  String _channelStatusLabel(dynamic value) {
    return switch (value?.toString()) {
      'verified' => 'تم التحقق من القناة',
      'pending' || 'pending_review' => 'بانتظار التحقق',
      'rejected' => 'تعذّر التحقق من القناة',
      _ => 'حالة التحقق غير محددة',
    };
  }

  Future<void> _linkYouTube() async {
    if (_linking) return;
    final id = _channelId.text.trim();
    final title = _channelTitle.text.trim();
    final url = _channelUrl.text.trim();
    if (id.isEmpty || title.isEmpty || url.isEmpty) {
      setState(() {
        _message = 'أدخل معرّف القناة واسمها ورابطها.';
        _messageIsError = true;
      });
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' ||
        (!const {'youtube.com', 'www.youtube.com', 'm.youtube.com'}.contains(uri.host.toLowerCase()))) {
      setState(() {
        _message = 'أدخل رابط قناة YouTube صالحاً يبدأ بـ https://www.youtube.com/';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _linking = true;
      _message = null;
    });
    try {
      final token = await _token();
      final response = await http.post(
        Uri.parse('$apiBaseUrl/api/v1/creator/channels/youtube'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'externalChannelId': id,
          'channelTitle': title,
          'channelUrl': url,
        }),
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        await _auth.clearToken();
        throw Exception('انتهت الجلسة. سجّل الدخول مجدداً.');
      }
      if (response.statusCode != 200 && response.statusCode != 201) {
        final body = response.body.isEmpty ? {} : jsonDecode(utf8.decode(response.bodyBytes));
        final code = body is Map ? body['code']?.toString() : null;
        final message = switch (code) {
          'workspace_required' => 'أنشئ مساحة المنشئ أولاً.',
          'channel_already_linked' => 'هذه القناة مرتبطة مسبقاً.',
          'invalid_channel_id' => 'معرّف القناة غير صالح.',
          'invalid_channel_title' => 'اسم القناة غير صالح.',
          'invalid_channel_url' => 'رابط القناة غير صالح.',
          _ => 'تعذر ربط القناة (HTTP ${response.statusCode}).',
        };
        throw Exception(message);
      }
      _channelId.clear();
      _channelTitle.clear();
      _channelUrl.clear();
      if (mounted) {
        setState(() {
          _message = 'تم ربط القناة. حالة التحقق تظهر في القائمة أدناه.';
          _messageIsError = false;
        });
      }
      await _load();
    } catch (error) {
      if (mounted) setState(() {
        _message = error.toString().replaceFirst('Exception: ', '');
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _linking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('مساحة منشئ المحتوى'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
                children: [
                  Container(
                    margin: const EdgeInsets.only(bottom: 18),
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.centerRight,
                        end: Alignment.bottomLeft,
                        colors: [Color(0xFF173B68), Color(0xFF2457A7), Color(0xFF168C83)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'مساحتك لصناعة المحتوى التعليمي',
                                style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'أنشئ حضورك التعليمي، واربط قنواتك، وتابع حالة طلبك وأعمالك.',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.video_camera_front_rounded, color: Colors.white, size: 40),
                      ],
                    ),
                  ),
                  if (_workspace != null) ...[
                    Card(
                      elevation: 0,
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: Color(0xFFE5EAF1)),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5F5EF),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(Icons.verified_outlined, color: Color(0xFF16845D)),
                        ),
                        title: Text('الصفحة: ${_workspace!['publicSlug'] ?? '—'}'),
                        subtitle: Text('الحالة: ${_workspaceStatusLabel(_workspace!['status'])}'),
                      ),
                    ),
                    if (_workspace!['status'] == 'rejected' || _workspace!['status'] == 'draft')
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: OutlinedButton.icon(
                          onPressed: _saving ? null : _resubmit,
                          icon: const Icon(Icons.replay),
                          label: const Text('إعادة تقديم مساحة المنشئ للمراجعة'),
                        ),
                      ),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.account_balance_wallet_outlined),
                        title: const Text('الأرباح والعمولات والتسويات'),
                        subtitle: const Text('عرض قيود العمولة والأرصدة وطلبات السحب المسجلة'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const CreatorFinancePage(),
                        )),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('ربط قناة YouTube', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'يُسجّل هذا الإجراء بيانات القناة ويرسلها للتحقق فقط. استيراد قوائم التشغيل والفيديوهات ومزامنتها تلقائياً غير متاح في هذه النسخة بعد.',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _channelId,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'معرّف القناة (Channel ID)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _channelTitle,
                      decoration: const InputDecoration(
                        labelText: 'اسم القناة',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _channelUrl,
                      keyboardType: TextInputType.url,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'رابط القناة',
                        hintText: 'https://www.youtube.com/@channel',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _linking ? null : _linkYouTube,
                        icon: const Icon(Icons.link),
                        label: Text(_linking ? 'جارٍ الربط...' : 'ربط القناة'),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('قنواتك المرتبطة', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    if (_channels.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('لم تربط أي قناة بعد.'),
                        ),
                      )
                    else
                      for (final channel in _channels)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.video_library_outlined),
                            title: Text(channel['channelTitle']?.toString() ?? '—'),
                            subtitle: Text(
                              '${channel['provider'] ?? 'YouTube'} • ${_channelStatusLabel(channel['verificationStatus'])}\n${channel['channelUrl'] ?? ''}',
                            ),
                            isThreeLine: true,
                          ),
                        ),
                  ] else ...[
                    const Text('ليس لديك مساحة منشئ بعد. أنشئ واحدة للبدء.'),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _slug,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'اسم الصفحة (slug)',
                        hintText: 'my-teaching-page',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('مجالات عملك', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      FilterChip(
                        label: const Text('مدرس مستقل'),
                        selected: _creatorTypes.contains('independent_teacher'),
                        onSelected: (selected) => setState(() {
                          if (selected) { _creatorTypes.add('independent_teacher'); } else { _creatorTypes.remove('independent_teacher'); }
                        }),
                      ),
                      FilterChip(
                        label: const Text('مدرب محترف'),
                        selected: _creatorTypes.contains('professional_trainer'),
                        onSelected: (selected) => setState(() {
                          if (selected) { _creatorTypes.add('professional_trainer'); } else { _creatorTypes.remove('professional_trainer'); }
                        }),
                      ),
                      FilterChip(
                        label: const Text('مدرس خصوصي'),
                        selected: _creatorTypes.contains('private_tutor'),
                        onSelected: (selected) => setState(() {
                          if (selected) { _creatorTypes.add('private_tutor'); } else { _creatorTypes.remove('private_tutor'); }
                        }),
                      ),
                      FilterChip(
                        label: const Text('محاضر جامعي'),
                        selected: _creatorTypes.contains('university_lecturer'),
                        onSelected: (selected) => setState(() {
                          if (selected) { _creatorTypes.add('university_lecturer'); } else { _creatorTypes.remove('university_lecturer'); }
                        }),
                      ),
                      FilterChip(
                        label: const Text('صانع محتوى تعليمي على YouTube'),
                        selected: _creatorTypes.contains('youtube_educator'),
                        onSelected: (selected) => setState(() {
                          if (selected) { _creatorTypes.add('youtube_educator'); } else { _creatorTypes.remove('youtube_educator'); }
                        }),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _saving ? null : _create,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('إنشاء مساحة المنشئ'),
                    ),
                  ],
                  if (_message != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _messageIsError
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  OutlinedButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AuthPage()),
                      );
                      _load();
                    },
                    child: const Text('الحساب / تسجيل الدخول'),
                  ),
                ],
              ),
      ),
    );
  }
}
