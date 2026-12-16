import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef AcademyInvitationAcceptor = Future<String?> Function(String invitationToken);

class AcceptAcademyInvitationPage extends StatefulWidget {
  const AcceptAcademyInvitationPage({this.acceptInvitation, super.key});

  final AcademyInvitationAcceptor? acceptInvitation;

  @override
  State<AcceptAcademyInvitationPage> createState() => _AcceptAcademyInvitationPageState();
}

class _AcceptAcademyInvitationPageState extends State<AcceptAcademyInvitationPage> {
  final _auth = AuthService();
  final _tokenController = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<String?> _acceptInvitation(String invitationToken) async {
    final accessToken = await _auth.ensureAccessToken();
    if (accessToken == null || accessToken.isEmpty) {
      throw Exception('سجّل الدخول أولاً بالحساب الذي استقبل الدعوة.');
    }
    final response = await http.post(
      Uri.parse('$apiBaseUrl/api/v1/academy-invitations/accept'),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'token': invitationToken}),
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      await _auth.clearToken();
      throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
    }
    if (response.statusCode != 200) {
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(utf8.decode(response.bodyBytes));
      final code = body is Map ? body['code']?.toString() : null;
      final message = switch (code) {
        'verified_matching_account_required' =>
          'يجب تسجيل الدخول بحساب نشط وبريد إلكتروني مؤكد يطابق البريد المدعو إليه.',
        'invitation_expired' => 'انتهت صلاحية الدعوة. اطلب من مدير الأكاديمية إنشاء دعوة جديدة.',
        'invitation_not_usable' => 'الدعوة لم تعد صالحة أو سبق استخدامها.',
        'membership_already_exists' => 'أنت عضو بالفعل في هذه الأكاديمية.',
        'invitation_or_account_not_found' => 'رمز الدعوة أو الحساب غير موجود.',
        _ => 'تعذر قبول الدعوة (HTTP ${response.statusCode}).',
      };
      throw Exception(message);
    }
    final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map ? body['academyId']?.toString() : null;
  }

  Future<void> _accept() async {
    if (_busy) return;
    final invitationToken = _tokenController.text.trim();
    if (invitationToken.isEmpty) {
      setState(() {
        _message = 'أدخل رمز الدعوة.';
        _error = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _error = false;
    });
    try {
      final academyId = await (widget.acceptInvitation ?? _acceptInvitation)(invitationToken);
      if (!mounted) return;
      setState(() {
        _message = 'تم قبول الدعوة والانضمام إلى الأكاديمية بنجاح.';
        _error = false;
        _tokenController.clear();
      });
      if (academyId != null && academyId.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('الأكاديمية: $academyId')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = e.toString().replaceFirst('Exception: ', '');
        _error = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('قبول دعوة أكاديمية')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              shrinkWrap: true,
              children: [
                const Icon(Icons.mail_lock_outlined, size: 52),
                const SizedBox(height: 16),
                Text(
                  'أدخل رمز الدعوة الذي أرسله مدير الأكاديمية. يجب أن تكون مسجلاً بالدخول إلى حساب يحمل البريد الإلكتروني المدعو إليه، وأن يكون البريد مؤكداً.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _tokenController,
                  minLines: 2,
                  maxLines: 3,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'رمز الدعوة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (_message != null)
                  Text(
                    _message!,
                    style: TextStyle(
                      color: _error
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : _accept,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('قبول الدعوة'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
