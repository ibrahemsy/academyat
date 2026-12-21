import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../../core/api_config.dart';
import '../../services/auth_service.dart';

typedef AssessmentLoader = Future<Map<String, dynamic>> Function();
typedef AssessmentSubmitter = Future<Map<String, dynamic>> Function(Map<String, List<String>> answers);

class AssessmentPage extends StatefulWidget {
  const AssessmentPage({
    required this.academyId,
    required this.courseId,
    required this.assessmentId,
    this.enrollmentId,
    this.levelId,
    this.loadAssessment,
    this.submitAssessment,
    this.locales = const ['ar', 'tr', 'en'],
    super.key,
  });

  final String academyId;
  final String courseId;
  final String assessmentId;
  final String? enrollmentId;
  final String? levelId;
  final AssessmentLoader? loadAssessment;
  final AssessmentSubmitter? submitAssessment;
  final List<String> locales;

  @override
  State<AssessmentPage> createState() => _AssessmentPageState();
}

class _AssessmentPageState extends State<AssessmentPage> {
  final _auth = AuthService();
  late Future<Map<String, dynamic>> _assessmentFuture;
  final Map<String, dynamic> _answers = {};
  bool _submitting = false;
  String? _resultMessage;
  bool _resultIsError = false;

  @override
  void initState() {
    super.initState();
    _assessmentFuture = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final injectedLoader = widget.loadAssessment;
    if (injectedLoader != null) return injectedLoader();
    final token = await _auth.ensureAccessToken();
    final headers = <String, String>{};
    if (token != null) headers['Authorization'] = 'Bearer $token';

    final uri = widget.levelId == null
        ? Uri.parse(
            '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(widget.academyId)}'
            '/courses/${Uri.encodeComponent(widget.courseId)}',
          )
        : Uri.parse(
            '$apiBaseUrl/api/v1/academies/${Uri.encodeComponent(widget.academyId)}'
            '/courses/${Uri.encodeComponent(widget.courseId)}'
            '/levels/${Uri.encodeComponent(widget.levelId!)}',
          );
    final response = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل الاختبار (HTTP ${response.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) throw const FormatException('صيغة المستوى غير صحيحة');
    final level = Map<String, dynamic>.from(decoded);
    final assessments = (level['assessments'] as List? ?? const [])
        .whereType<Map>();
    for (final item in assessments) {
      if (item['id']?.toString() == widget.assessmentId) {
        return Map<String, dynamic>.from(item);
      }
    }
    throw Exception('الاختبار غير موجود ضمن هذا المستوى.');
  }

  String _localizedText(dynamic value, String fallback) {
    if (value is Map) {
      for (final locale in widget.locales) {
        final localized = value[locale]?.toString().trim() ?? '';
        if (localized.isNotEmpty) return localized;
      }
      for (final candidate in value.values) {
        final localized = candidate?.toString().trim() ?? '';
        if (localized.isNotEmpty) return localized;
      }
    }

    final plainText = value?.toString().trim() ?? '';
    return plainText.isEmpty ? fallback : plainText;
  }

  bool _isAnswered(Map<String, dynamic> question) {
    final id = question['id']?.toString() ?? 'q';
    final answer = _answers[id];
    if (answer is List) {
      return answer.any((item) => item.toString().trim().isNotEmpty);
    }
    return answer != null && answer.toString().trim().isNotEmpty;
  }

  String _submissionErrorMessage(Object? code) {
    return switch (code?.toString()) {
      'required_question_unanswered' =>
        'أجب عن جميع الأسئلة الإلزامية قبل تسليم الاختبار.',
      'invalid_question_required_flag' =>
        'تعريف أحد أسئلة الاختبار غير صالح. يرجى إبلاغ المدرّس.',
      'invalid_answers' =>
        'تعذر قراءة الإجابات المرسلة. راجع إجاباتك ثم حاول مجدداً.',
      'unknown_question_answer' =>
        'تغيرت أسئلة الاختبار. أعد تحميل الاختبار قبل التسليم.',
      _ => code?.toString() ?? 'تعذر تسليم الاختبار. حاول مجدداً.',
    };
  }

  Future<void> _submit(List<Map<String, dynamic>> questions) async {
    if (_submitting) return;
    final unanswered = questions
        .where((question) => question['required'] != false && !_isAnswered(question))
        .length;
    if (unanswered > 0) {
      setState(() {
        _resultMessage = 'أجب عن جميع الأسئلة المطلوبة قبل التسليم. الأسئلة المتبقية: $unanswered';
        _resultIsError = true;
      });
      return;
    }
    final enrollmentId = widget.enrollmentId;
    if (enrollmentId == null) {
      setState(() {
        _resultMessage = 'يجب أن تكون مسجلاً في الدورة لتسليم الاختبار.';
        _resultIsError = true;
      });
      return;
    }
    setState(() {
      _submitting = true;
      _resultMessage = null;
    });
    try {
      final normalizedAnswers = <String, List<String>>{};
      for (final entry in _answers.entries) {
        final values = entry.value is List
            ? (entry.value as List).map((item) => item.toString()).toList()
            : [entry.value.toString()];
        final cleaned = values
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
        if (cleaned.isNotEmpty) {
          normalizedAnswers[entry.key] = cleaned;
        }
      }
      Map<String, dynamic> body;
      final injectedSubmitter = widget.submitAssessment;
      if (injectedSubmitter != null) {
        body = await injectedSubmitter(normalizedAnswers);
      } else {
        final token = await _auth.ensureAccessToken();
        if (token == null || token.isEmpty) {
          throw Exception('انتهت جلسة الدخول. سجّل الدخول مجدداً.');
        }
        if (!mounted) return;
        final submitUri = widget.levelId == null
            ? Uri.parse(
                '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(enrollmentId)}'
                '/academies/${Uri.encodeComponent(widget.academyId)}'
                '/courses/${Uri.encodeComponent(widget.courseId)}'
                '/assessments/${Uri.encodeComponent(widget.assessmentId)}/attempts',
              )
            : Uri.parse(
                '$apiBaseUrl/api/v1/learning/enrollments/${Uri.encodeComponent(enrollmentId)}'
                '/academies/${Uri.encodeComponent(widget.academyId)}'
                '/courses/${Uri.encodeComponent(widget.courseId)}'
                '/levels/${Uri.encodeComponent(widget.levelId!)}'
                '/assessments/${Uri.encodeComponent(widget.assessmentId)}/attempts',
              );
        final response = await http.post(
          submitUri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({'answers': normalizedAnswers}),
        ).timeout(const Duration(seconds: 20));
        final decoded = response.body.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(utf8.decode(response.bodyBytes));
        if (response.statusCode != 200 && response.statusCode != 201) {
          final code = decoded is Map
              ? decoded['message'] ?? decoded['code']
              : null;
          final message = _submissionErrorMessage(
            code ?? 'تعذر تسليم الاختبار (HTTP ${response.statusCode})',
          );
          throw Exception(message);
        }
        if (decoded is! Map) throw const FormatException('استجابة تسليم الاختبار غير صحيحة.');
        body = Map<String, dynamic>.from(decoded);
      }
      final score = body['score'];
      final maxScore = body['maxScore'];
      final passed = body['passed'];
      final resultText = score != null && maxScore != null && passed is bool
          ? 'تم التسليم. النتيجة: $score من $maxScore. '
              '${passed ? 'اجتزت الاختبار بنجاح.' : 'لم تجتز الاختبار.'}'
          : score != null && maxScore != null
              ? 'تم التسليم. النتيجة: $score من $maxScore'
              : score != null
                  ? 'تم التسليم. النتيجة: $score'
                  : 'تم تسليم الاختبار بنجاح.';
      if (mounted) {
        setState(() {
          _resultMessage = resultText;
          _resultIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        final rawMessage = e.toString().replaceFirst('Exception: ', '');
        setState(() {
          _resultMessage = _submissionErrorMessage(rawMessage);
          _resultIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('اختبار ${widget.assessmentId}')),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _assessmentFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 40),
                      const SizedBox(height: 12),
                      Text(
                        snapshot.error.toString().replaceFirst('Exception: ', ''),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _resultMessage = null;
                            _assessmentFuture = _load();
                          });
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              );
            }
            final data = snapshot.data!;
            final title = _localizedText(data['title'], widget.assessmentId);
            final questions = (data['questions'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();

            final requiredQuestions = questions
                .where((question) => question['required'] != false)
                .toList();
            final answeredRequired = requiredQuestions
                .where(_isAnswered)
                .length;
            final completion = requiredQuestions.isEmpty
                ? 1.0
                : answeredRequired / requiredQuestions.length;

            return ListView(
              padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 20),
                  padding: const EdgeInsets.all(21),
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
                            Text(
                              title.toString(),
                              style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              'أجب عن الأسئلة ثم أرسل إجاباتك لحفظ المحاولة واحتساب النتيجة.',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.9), height: 1.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.assignment_turned_in_rounded, color: Colors.white, size: 40),
                    ],
                  ),
                ),
                Card(
                  elevation: 0,
                  color: const Color(0xFFF1F5FA),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.checklist_rounded, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'الإجابة عن الأسئلة المطلوبة: $answeredRequired من ${requiredQuestions.length}',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text('${(completion * 100).round()}%'),
                          ],
                        ),
                        const SizedBox(height: 9),
                        LinearProgressIndicator(value: completion),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('أسئلة الاختبار (${questions.length})', style: Theme.of(context).textTheme.titleLarge),
                ),
                if (questions.isEmpty)
                  const Text('لا توجد أسئلة في هذا الاختبار.')
                else
                  for (var i = 0; i < questions.length; i++) ...[
                    _QuestionCard(
                      index: i + 1,
                      question: questions[i],
                      locales: widget.locales,
                      onChanged: (qid, value) {
                        if (!_submitting && (_resultMessage == null || _resultIsError)) {
                          setState(() => _answers[qid] = value);
                        }
                      },
                      value: _answers[questions[i]['id']?.toString() ?? 'q${i + 1}'],
                    ),
                    const SizedBox(height: 12),
                  ],
                if (_resultMessage != null) ...[
                  Text(
                    _resultMessage!,
                    style: TextStyle(
                      color: _resultIsError
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                FilledButton.icon(
                  key: const ValueKey('assessment-submit-button'),
                  onPressed: _submitting || questions.isEmpty || (_resultMessage != null && !_resultIsError) ? null : () => _submit(questions),
                  icon: _submitting
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: const Text('تسليم الإجابات'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    required this.index,
    required this.question,
    required this.onChanged,
    required this.locales,
    this.value,
  });

  final int index;
  final Map<String, dynamic> question;
  final void Function(String questionId, dynamic value) onChanged;
  final List<String> locales;
  final dynamic value;

  List<MapEntry<String, String>> _localizedEntries(dynamic source) {
    if (source is! Map) {
      final text = source?.toString().trim() ?? '';
      return text.isEmpty ? const [] : [MapEntry(locales.isEmpty ? 'ar' : locales.first, text)];
    }

    final entries = <MapEntry<String, String>>[];
    final seen = <String>{};
    for (final locale in locales) {
      final key = locale.trim();
      if (key.isEmpty || !seen.add(key)) continue;
      final text = source[key]?.toString().trim() ?? '';
      if (text.isNotEmpty) entries.add(MapEntry(key, text));
    }
    if (entries.isEmpty) {
      for (final entry in source.entries) {
        final text = entry.value?.toString().trim() ?? '';
        if (text.isNotEmpty) entries.add(MapEntry(entry.key.toString(), text));
      }
    }
    return entries;
  }

  Widget _localizedContent(
    BuildContext context,
    dynamic source, {
    bool prominent = false,
  }) {
    final entries = _localizedEntries(source);
    if (entries.length <= 1) {
      return Text(
        entries.isEmpty ? '' : entries.first.value,
        style: prominent ? Theme.of(context).textTheme.titleMedium : null,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < entries.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
            child: Text(
              entries[i].value,
              style: i == 0
                  ? (prominent ? Theme.of(context).textTheme.titleMedium : null)
                  : Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = question['id']?.toString() ?? 'q$index';
    final prompt = question['prompt'] ?? question['text'] ?? id;
    final type = question['type']?.toString() ?? 'short_answer';
    final choices = (question['choices'] as List? ?? question['options'] as List? ?? const []);

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE5EAF1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$index. '),
                      Expanded(child: _localizedContent(context, prompt, prominent: true)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: type == 'short_answer'
                        ? Theme.of(context).colorScheme.surfaceContainerHighest
                        : (question['required'] == false
                            ? Theme.of(context).colorScheme.tertiaryContainer
                            : Theme.of(context).colorScheme.primaryContainer),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    question['required'] == false ? 'اختياري' : 'إلزامي',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (type == 'single_choice' || type == 'multiple_choice' || type == 'true_false')
              ...choices.whereType<Map>().map((c) {
                final cid = c['id']?.toString() ?? c['value']?.toString() ?? '';
                final label = c['label'] ?? c['text'] ?? cid;
                if (type == 'single_choice' || type == 'true_false') {
                  return RadioListTile<String>(
                    title: _localizedContent(context, label),
                    value: cid,
                    groupValue: value?.toString(),
                    onChanged: (v) => onChanged(id, v),
                  );
                }
                final selected = value is List && value.contains(cid);
                return CheckboxListTile(
                  title: _localizedContent(context, label),
                  value: selected,
                  onChanged: (checked) {
                    final list = List<String>.from(value is List ? value : const []);
                    if (checked == true) {
                      list.add(cid);
                    } else {
                      list.remove(cid);
                    }
                    onChanged(id, list);
                  },
                );
              })
            else
              TextField(
                onChanged: (v) => onChanged(id, v),
                decoration: const InputDecoration(
                  labelText: 'إجابتك',
                  border: OutlineInputBorder(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
