import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../core/api_config.dart';
import '../../core/course_locale_profile.dart';
import '../../services/auth_service.dart';
import '../../services/media_service.dart';
import 'assessment_page.dart';
import 'pdf_viewer_page.dart';
import 'video_player_page.dart';

typedef LessonConceptsLoader = Future<List<Map<String, dynamic>>> Function();

class LessonContentPage extends StatefulWidget {
  const LessonContentPage({
    required this.academyId,
    required this.courseId,
    required this.levelId,
    required this.lesson,
    this.enrollmentId,
    this.locales = const ['ar', 'tr', 'en'],
    this.loadConcepts,
    this.loadAssessment,
    super.key,
  });

  final String academyId;
  final String courseId;
  final String levelId;
  final Map<String, dynamic> lesson;
  final String? enrollmentId;
  final List<String> locales;
  final LessonConceptsLoader? loadConcepts;
  final Future<Map<String, dynamic>> Function(String assessmentId)? loadAssessment;

  @override
  State<LessonContentPage> createState() => _LessonContentPageState();
}

class _LessonContentPageState extends State<LessonContentPage> {
  final AuthService _auth = AuthService();
  final MediaService _media = MediaService();
  late final Future<List<Map<String, dynamic>>> _conceptsFuture;

  String _localized(dynamic value, {String fallback = ''}) =>
      localizedCourseValue(value, widget.locales, fallback: fallback);

  List<Map<String, dynamic>> get _blocks {
    final content = widget.lesson['content'];
    if (content is! Map || content['blocks'] is! List) return const [];
    return (content['blocks'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    final needsConcepts = _blocks.any(
      (block) => block['type']?.toString() == 'vocabulary_card',
    );
    _conceptsFuture = !needsConcepts
        ? Future<List<Map<String, dynamic>>>.value(const [])
        : widget.loadConcepts?.call() ?? _loadConcepts();
  }

  Future<List<Map<String, dynamic>>> _loadConcepts() async {
    final token = await _auth.ensureAccessToken();
    final uri = Uri.parse(
      apiBaseUrl + '/api/v1/academies/' + Uri.encodeComponent(widget.academyId) +
      '/courses/' + Uri.encodeComponent(widget.courseId) + '/concepts',
    ).replace(queryParameters: {'locales': widget.locales.join(',')});
    final headers = <String, String>{'Accept': 'application/json'};
    if (token != null && token.isNotEmpty) headers['Authorization'] = 'Bearer ' + token;
    final response = await http.get(uri, headers: headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception('تعذر تحميل مكتبة المفاهيم (HTTP ' + response.statusCode.toString() + ').');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map || decoded['items'] is! List) {
      throw const FormatException('استجابة مكتبة المفاهيم غير صحيحة.');
    }
    return (decoded['items'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<void> _openAsset(String title, String assetId, String kind) async {
    if (assetId.isEmpty) return;
    try {
      final access = await _media.resolveStreamAccess(assetId);
      if (!mounted) return;
      if (kind == 'pdf') {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PdfViewerPage(title: title, pdfUrl: access.streamUrl),
        ));
      } else if (kind == 'video') {
        await openLessonVideo(
          context,
          title: title,
          streamUrl: access.streamUrl,
          accessToken: access.mediaAccessToken,
        );
      } else if (kind == 'audio') {
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => AudioPlayerPage(
            title: title,
            streamUrl: access.streamUrl,
            accessToken: access.mediaAccessToken,
          ),
        ));
      } else {
        final uri = Uri.tryParse(access.streamUrl);
        if (uri == null || !uri.hasAuthority ||
            (uri.scheme != 'https' && uri.scheme != 'http')) {
          throw const FormatException('رابط الملف غير صالح.');
        }
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  void _openAssessment(String assessmentId) {
    if (assessmentId.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AssessmentPage(
        academyId: widget.academyId,
        courseId: widget.courseId,
        assessmentId: assessmentId,
        enrollmentId: widget.enrollmentId,
        levelId: widget.levelId,
        locales: widget.locales,
        loadAssessment: widget.loadAssessment == null
            ? null
            : () => widget.loadAssessment!(assessmentId),
      ),
    ));
  }

  TextSpan _formattedText(String text, TextStyle base) {
    final pattern = RegExp(r'(\*\*[^*]+\*\*|\x60[^\x60]+\x60)');
    final children = <TextSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        children.add(TextSpan(
          text: token.substring(2, token.length - 2),
          style: base.copyWith(fontWeight: FontWeight.bold),
        ));
      } else {
        children.add(TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(
            fontFamily: 'monospace',
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ));
      }
      cursor = match.end;
    }
    if (cursor < text.length) children.add(TextSpan(text: text.substring(cursor)));
    return TextSpan(style: base, children: children);
  }

  Widget _textBlock(dynamic value, {bool heading = false, bool quote = false}) {
    final text = _localized(value);
    final base = heading
        ? Theme.of(context).textTheme.titleLarge!
        : Theme.of(context).textTheme.bodyLarge!;
    final style = quote
        ? base.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)
        : base;
    final child = SelectableText.rich(_formattedText(text, style));
    if (!quote) return child;
    return Container(
      padding: const EdgeInsetsDirectional.only(start: 14, top: 8, bottom: 8),
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3),
        ),
      ),
      child: child,
    );
  }

  Widget _renderBlock(Map<String, dynamic> block, List<Map<String, dynamic>> concepts) {
    final type = block['type']?.toString() ?? 'unknown';
    final title = _localized(block['title'], fallback: type);
    final text = block['text'];
    switch (type) {
      case 'text':
      case 'rich_text':
        return _textBlock(text ?? block['body']);
      case 'heading':
        return _textBlock(text ?? block['title'], heading: true);
      case 'quote':
        return _textBlock(text ?? block['quote'], quote: true);
      case 'callout':
        final tone = block['calloutTone']?.toString() ?? 'info';
        final icon = switch (tone) {
          'tip' => Icons.lightbulb_outline,
          'warning' => Icons.warning_amber_outlined,
          'success' => Icons.check_circle_outline,
          _ => Icons.info_outline,
        };
        return Card(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon),
                const SizedBox(width: 10),
                Expanded(child: _textBlock(text ?? block['body'])),
              ],
            ),
          ),
        );
      case 'image':
      case 'diagram':
        return _ProtectedImage(
          assetId: block['assetId']?.toString() ??
              block['imageAssetId']?.toString() ?? '',
          altText: _localized(block['altText'], fallback: title),
          media: _media,
        );
      case 'video':
      case 'audio':
      case 'pdf':
      case 'file':
        final assetId = block['assetId']?.toString() ??
            block['videoAssetId']?.toString() ??
            block['audioAssetId']?.toString() ?? '';
        final kind = type == 'video' ? 'video' :
            type == 'audio' ? 'audio' : type == 'pdf' ? 'pdf' : 'file';
        return Card(
          child: ListTile(
            leading: Icon(kind == 'video' ? Icons.play_circle_outline :
                kind == 'audio' ? Icons.headphones_outlined :
                kind == 'pdf' ? Icons.picture_as_pdf_outlined : Icons.attach_file),
            title: Text(title.isEmpty ? 'فتح المادة المرفقة' : title),
            subtitle: Text(assetId),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openAsset(title, assetId, kind),
          ),
        );
      case 'audio_text':
        final audioId = block['audioAssetId']?.toString() ?? '';
        final segments = (block['segments'] as List? ?? const [])
            .whereType<Map>().toList(growable: false);
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.hearing_outlined),
                  title: Text(title.isEmpty ? 'استمع واقرأ' : title),
                  trailing: IconButton(
                    tooltip: 'تشغيل الصوت',
                    onPressed: () => _openAsset(title, audioId, 'audio'),
                    icon: const Icon(Icons.play_arrow),
                  ),
                ),
                for (final segment in segments)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Text((segment['startMs'] ?? segment['start'] ?? '').toString(),
                            style: Theme.of(context).textTheme.labelSmall),
                        const SizedBox(width: 12),
                        Expanded(child: _textBlock(segment['text'])),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      case 'table':
        return _renderTable(block);
      case 'formula':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            block['expression']?.toString() ?? block['formula']?.toString() ?? '',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFamily: 'monospace'),
          ),
        );
      case 'dialogue':
        return _renderDialogue(block);
      case 'flashcards':
        final cards = (block['cards'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList(growable: false);
        return _FlashcardDeck(cards: cards, locales: widget.locales);
      case 'vocabulary_card':
        final key = block['conceptId']?.toString();
        Map<String, dynamic>? concept;
        for (final item in concepts) {
          if (item['conceptId']?.toString() == key || item['id']?.toString() == key) {
            concept = item;
            break;
          }
        }
        if (concept == null) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.translate),
              title: const Text('مفهوم لغوي غير متاح'),
              subtitle: Text(key ?? 'conceptId غير محدد'),
            ),
          );
        }
        return _VocabularyConceptCard(
          academyId: widget.academyId,
          courseId: widget.courseId,
          enrollmentId: widget.enrollmentId,
          concept: concept,
          locales: widget.locales,
          media: _media,
        );
      case 'quiz_ref':
        return Card(
          child: ListTile(
            leading: const Icon(Icons.quiz_outlined),
            title: Text(title.isEmpty ? 'اختبار قصير' : title),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => _openAssessment(block['assessmentId']?.toString() ?? ''),
          ),
        );
      case 'experiment':
        return _renderExperiment(block);
      case 'spreadsheet_exercise':
      case 'code_exercise':
      case 'interactive_activity':
        return _renderActivity(block, type);
      case 'code':
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            block['code']?.toString() ?? '',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        );
      default:
        return Card(
          child: ExpansionTile(
            title: Text('محتوى إضافي: ' + type),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText(
                  const JsonEncoder.withIndent('  ').convert(block),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _renderExperiment(Map<String, dynamic> block) {
    final title = _localized(block['title'], fallback: 'تجربة علمية');
    final subject = block['subject']?.toString() ?? 'general';
    final subjectLabel = switch (subject) {
      'physics' => 'الفيزياء',
      'chemistry' => 'الكيمياء',
      'biology' => 'الأحياء',
      'mathematics' => 'الرياضيات',
      'computer_science' => 'علوم الحاسوب',
      _ => 'تجربة تعليمية',
    };
    final objective = _localized(block['objective']);
    final safetyNotes = _localized(block['safetyNotes']);
    final expectedResult = _localized(block['expectedResult']);
    final materials = (block['materials'] as List? ?? const [])
        .map((item) => item is Map
            ? _localized(item['name'] ?? item['label'] ?? item)
            : item?.toString() ?? '')
        .where((value) => value.trim().isNotEmpty)
        .toList(growable: false);
    final steps = (block['steps'] as List? ?? const [])
        .whereType<Map>()
        .toList(growable: false);
    final mediaAssetId = block['mediaAssetId']?.toString() ?? '';
    final mediaKind = block['mediaKind']?.toString() ?? 'video';
    final simulation = block['simulation'];
    final simulationKind =
        simulation is Map ? simulation['kind']?.toString() ?? '' : '';

    Widget sectionTitle(IconData icon, String label) => Padding(
          padding: const EdgeInsetsDirectional.only(top: 12, bottom: 6),
          child: Row(
            children: [
              Icon(icon, size: 18),
              const SizedBox(width: 8),
              Text(label, style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.science_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                Chip(label: Text(subjectLabel)),
              ],
            ),
            if (objective.isNotEmpty) ...[
              sectionTitle(Icons.flag_outlined, 'هدف التجربة'),
              Text(objective),
            ],
            if (materials.isNotEmpty) ...[
              sectionTitle(Icons.inventory_2_outlined, 'المواد والأدوات'),
              for (final material in materials)
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.check_circle_outline, size: 18),
                  title: Text(material),
                  contentPadding: EdgeInsets.zero,
                ),
            ],
            if (steps.isNotEmpty) ...[
              sectionTitle(Icons.format_list_numbered, 'خطوات التنفيذ'),
              for (var index = 0; index < steps.length; index++)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 14,
                    child: Text((index + 1).toString()),
                  ),
                  title: Text(_localized(
                    steps[index]['instruction'] ??
                        steps[index]['title'] ??
                        steps[index]['text'],
                    fallback: 'الخطوة ${index + 1}',
                  )),
                  subtitle: steps[index]['hint'] == null
                      ? null
                      : Text(_localized(steps[index]['hint'])),
                ),
            ],
            if (simulationKind == 'ohms_law' ||
                simulationKind == 'hookes_law' ||
                simulationKind == 'ph_scale' ||
                simulationKind == 'simple_pendulum' ||
                simulationKind == 'density_lab' ||
                simulationKind == 'boyles_law' ||
                simulationKind == 'wave_motion' ||
                simulationKind == 'series_parallel_circuit' ||
                simulationKind == 'newtons_second_law' ||
                simulationKind == 'molarity_dilution' ||
                simulationKind == 'acid_base_titration') ...[
              sectionTitle(Icons.science_outlined, 'محاكاة تفاعلية'),
              if (simulationKind == 'ohms_law')
                _OhmsLawSimulation(
                  key: ValueKey(
                    'ohms-law-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'hookes_law')
                _HookesLawSimulation(
                  key: ValueKey(
                    'hookes-law-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'ph_scale')
                _PhScaleSimulation(
                  key: ValueKey(
                    'ph-scale-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'simple_pendulum')
                _SimplePendulumSimulation(
                  key: ValueKey(
                    'simple-pendulum-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'density_lab')
                _DensityLabSimulation(
                  key: ValueKey(
                    'density-lab-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'boyles_law')
                _BoylesLawSimulation(
                  key: ValueKey(
                    'boyles-law-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'wave_motion')
                _WaveMotionSimulation(
                  key: ValueKey(
                    'wave-motion-' + (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'series_parallel_circuit')
                _SeriesParallelCircuitSimulation(
                  key: ValueKey(
                    'series-parallel-circuit-' +
                        (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'newtons_second_law')
                _NewtonSecondLawSimulation(
                  key: ValueKey(
                    'newtons-second-law-' +
                        (block['id']?.toString() ?? title),
                  ),
                )
              else if (simulationKind == 'molarity_dilution')
                _MolarityDilutionSimulation(
                  key: ValueKey(
                    'molarity-dilution-' +
                        (block['id']?.toString() ?? title),
                  ),
                )
              else
                _AcidBaseTitrationSimulation(
                  key: ValueKey(
                    'acid-base-titration-' +
                        (block['id']?.toString() ?? title),
                  ),
                ),
            ],
            if (expectedResult.isNotEmpty) ...[
              sectionTitle(Icons.lightbulb_outline, 'النتيجة المتوقعة'),
              Text(expectedResult),
            ],
            if (safetyNotes.isNotEmpty) ...[
              sectionTitle(Icons.health_and_safety_outlined, 'السلامة'),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(safetyNotes),
              ),
            ],
            if (mediaAssetId.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.perm_media_outlined),
                title: const Text('فتح مادة التجربة المرفقة'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => _openAsset(title, mediaAssetId, mediaKind),
              ),
            if (objective.isEmpty &&
                materials.isEmpty &&
                steps.isEmpty &&
                safetyNotes.isEmpty &&
                expectedResult.isEmpty &&
                mediaAssetId.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('لم تُضف تفاصيل التجربة بعد.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _renderTable(Map<String, dynamic> block) {
    final columns = (block['columns'] as List? ?? const [])
        .map((value) => value is Map
            ? _localized(value['title'] ?? value['label'])
            : value.toString())
        .toList(growable: false);
    final rows = (block['rows'] as List? ?? const [])
        .whereType<List>()
        .map((row) => row.map((cell) => cell is Map
            ? _localized(cell)
            : cell?.toString() ?? '').toList(growable: false))
        .toList(growable: false);
    if (columns.isEmpty || rows.isEmpty) {
      return const Card(child: Padding(
        padding: EdgeInsets.all(12),
        child: Text('الجدول غير مكتمل.'),
      ));
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: columns.map((value) => DataColumn(label: Text(value))).toList(),
        rows: rows.map((row) => DataRow(
          cells: List.generate(
            columns.length,
            (index) => DataCell(Text(index < row.length ? row[index] : '')),
          ),
        )).toList(),
      ),
    );
  }

  Widget _renderDialogue(Map<String, dynamic> block) {
    final turns = (block['turns'] as List? ?? const []).whereType<Map>();
    return Column(
      children: [
        for (final turn in turns)
          Card(
            child: ListTile(
              leading: CircleAvatar(child: Text((turn['speaker']?.toString() ?? '?').characters.first)),
              title: Text(_localized(turn['speaker'])),
              subtitle: _textBlock(turn['text']),
            ),
          ),
      ],
    );
  }

  Widget _renderActivity(Map<String, dynamic> block, String type) {
    final steps = block['taskSteps'] is List
        ? (block['taskSteps'] as List).whereType<Map>().toList()
        : block['steps'] is List
            ? (block['steps'] as List).whereType<Map>().toList()
            : const <Map>[];
    final title = _localized(block['title'],
        fallback: type == 'spreadsheet_exercise' ? 'تمرين جدول بيانات' : 'نشاط تطبيقي');
    final assetId = block['workbookAssetId']?.toString() ??
        block['assetId']?.toString() ?? '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            if (assetId.isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.file_open_outlined),
                title: const Text('فتح ملف التمرين'),
                onTap: () => _openAsset(title, assetId, 'file'),
              ),
            for (var i = 0; i < steps.length; i++)
              ListTile(
                leading: CircleAvatar(child: Text((i + 1).toString())),
                title: Text(_localized(steps[i]['title'] ??
                    steps[i]['instruction'] ?? steps[i]['text'])),
                subtitle: steps[i]['hint'] == null ? null : Text(_localized(steps[i]['hint'])),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _localized(
      widget.lesson['title'],
      fallback: widget.lesson['id']?.toString() ?? 'درس',
    );
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _blocks.isEmpty
            ? const Center(child: Text('لا يوجد محتوى نصي لهذا الدرس بعد.'))
            : FutureBuilder<List<Map<String, dynamic>>>(
                future: _conceptsFuture,
                builder: (context, snapshot) {
                  final concepts = snapshot.data ?? const <Map<String, dynamic>>[];
                  final hasVocabulary = _blocks.any(
                    (block) => block['type']?.toString() == 'vocabulary_card',
                  );
                  if (hasVocabulary && snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (hasVocabulary && snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(snapshot.error.toString().replaceFirst('Exception: ', '')),
                      ),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _blocks.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) => _renderBlock(_blocks[index], concepts),
                  );
                },
              ),
      ),
    );
  }
}

class _OhmsLawSimulation extends StatefulWidget {
  const _OhmsLawSimulation({super.key});

  @override
  State<_OhmsLawSimulation> createState() => _OhmsLawSimulationState();
}

class _OhmsLawSimulationState extends State<_OhmsLawSimulation> {
  double _voltage = 6;
  double _resistance = 100;

  double get _current => _voltage / _resistance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر قانون أوم',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('شدة التيار = الجهد ÷ المقاومة  |  I = V / R'),
            const SizedBox(height: 16),
            Text('فرق الجهد: ${_voltage.toStringAsFixed(0)} فولت'),
            Slider(
              key: const ValueKey('ohms-law-voltage-slider'),
              min: 1,
              max: 24,
              divisions: 23,
              value: _voltage,
              label: _voltage.toStringAsFixed(0) + ' V',
              onChanged: (value) => setState(() => _voltage = value),
            ),
            const SizedBox(height: 8),
            Text('المقاومة: ${_resistance.toStringAsFixed(0)} أوم'),
            Slider(
              key: const ValueKey('ohms-law-resistance-slider'),
              min: 10,
              max: 1000,
              divisions: 99,
              value: _resistance,
              label: _resistance.toStringAsFixed(0) + ' Ω',
              onChanged: (value) => setState(() => _resistance = value),
            ),
            const SizedBox(height: 12),
            Text(
              'شدة التيار: ${_current.toStringAsFixed(3)} أمبير',
              key: const ValueKey('ohms-law-current-result'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (_current / 2.4).clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
            ),
            const SizedBox(height: 8),
            Text(
              'عند ثبات المقاومة، زيادة الجهد ترفع التيار. وعند ثبات الجهد، '
              'زيادة المقاومة تخفض التيار.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'محاكاة حسابية تعليمية فقط؛ لا تمثل توصيلاً كهربائياً حقيقياً. '
              'لا تنفّذ تجربة عملية إلا بإشراف مختص وبمصدر منخفض الجهد.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HookesLawSimulation extends StatefulWidget {
  const _HookesLawSimulation({super.key});

  @override
  State<_HookesLawSimulation> createState() => _HookesLawSimulationState();
}

class _HookesLawSimulationState extends State<_HookesLawSimulation> {
  double _springConstant = 50;
  double _extension = 0.10;

  double get _force => _springConstant * _extension;
  double get _energy => 0.5 * _springConstant * _extension * _extension;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('مختبر قانون هوك للمرونة', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text('قوة النابض = ثابت النابض × الاستطالة  |  F = k × x'),
            const SizedBox(height: 16),
            Text(
              'ثابت النابض: ${_springConstant.toStringAsFixed(0)} نيوتن/متر',
            ),
            Slider(
              key: const ValueKey('hookes-law-spring-constant-slider'),
              min: 10,
              max: 200,
              divisions: 19,
              value: _springConstant,
              label: _springConstant.toStringAsFixed(0) + ' N/m',
              onChanged: (value) => setState(() => _springConstant = value),
            ),
            const SizedBox(height: 8),
            Text(
              'الاستطالة: ${(_extension * 100).toStringAsFixed(0)} سم',
            ),
            Slider(
              key: const ValueKey('hookes-law-extension-slider'),
              min: 0.01,
              max: 0.50,
              divisions: 49,
              value: _extension,
              label: (_extension * 100).toStringAsFixed(0) + ' cm',
              onChanged: (value) => setState(() => _extension = value),
            ),
            const SizedBox(height: 12),
            Text(
              'قوة النابض: ${_force.toStringAsFixed(2)} نيوتن',
              key: const ValueKey('hookes-law-force-result'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'طاقة الوضع المرونية: ${_energy.toStringAsFixed(3)} جول',
              key: const ValueKey('hookes-law-energy-result'),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: (_force / 100).clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
            ),
            const SizedBox(height: 8),
            Text(
              'في المجال المرن، تزداد القوة طردياً مع الاستطالة عند ثبات ثابت النابض.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'نموذج رياضي مبسط لنابض مثالي ضمن المجال المرن؛ لا يحاكي '
              'الانكسار أو الاحتكاك أو السلوك غير الخطي للمواد الحقيقية.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhScaleSimulation extends StatefulWidget {
  const _PhScaleSimulation({super.key});

  @override
  State<_PhScaleSimulation> createState() => _PhScaleSimulationState();
}

class _PhScaleSimulationState extends State<_PhScaleSimulation> {
  double _ph = 7.0;

  double get _pOH => 14.0 - _ph;
  double get _hydrogenIonConcentration => math.pow(10.0, -_ph).toDouble();
  double get _hydroxideIonConcentration => math.pow(10.0, -_pOH).toDouble();

  String get _classification {
    if (_ph < 7.0) return 'محلول حمضي';
    if (_ph > 7.0) return 'محلول قاعدي';
    return 'محلول متعادل';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر مقياس الأس الهيدروجيني pH',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('عند 25 درجة مئوية: pH + pOH = 14'),
            const SizedBox(height: 16),
            Text('قيمة pH: ${_ph.toStringAsFixed(1)}'),
            Slider(
              key: const ValueKey('ph-scale-slider'),
              min: 0,
              max: 14,
              divisions: 140,
              value: _ph,
              label: _ph.toStringAsFixed(1),
              onChanged: (value) => setState(() => _ph = value),
            ),
            const SizedBox(height: 10),
            Text(
              _classification,
              key: const ValueKey('ph-scale-classification'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'قيمة pOH: ${_pOH.toStringAsFixed(1)}',
              key: const ValueKey('ph-scale-poh'),
            ),
            Text(
              'تركيز أيونات الهيدروجين [H⁺]: '
              '${_hydrogenIonConcentration.toStringAsExponential(1)} مول/لتر',
              key: const ValueKey('ph-scale-hydrogen-concentration'),
            ),
            Text(
              'تركيز أيونات الهيدروكسيد [OH⁻]: '
              '${_hydroxideIonConcentration.toStringAsExponential(1)} مول/لتر',
              key: const ValueKey('ph-scale-hydroxide-concentration'),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: (_ph / 14.0).clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
            ),
            const SizedBox(height: 8),
            Text(
              'انخفاض pH يعني زيادة تركيز أيونات الهيدروجين، وارتفاعه يعني '
              'زيادة الطابع القاعدي للمحلول.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'نموذج تعليمي للمحاليل المائية المخففة عند 25°C، ضمن المجال '
              'التقليدي من 0 إلى 14. لا يستبدل القياس المخبري الفعلي.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _SimplePendulumSimulation extends StatefulWidget {
  const _SimplePendulumSimulation({super.key});

  @override
  State<_SimplePendulumSimulation> createState() =>
      _SimplePendulumSimulationState();
}

class _SimplePendulumSimulationState extends State<_SimplePendulumSimulation> {
  double _length = 1.0;
  double _gravity = 9.8;

  double get _period => 2.0 * math.pi * math.sqrt(_length / _gravity);
  double get _frequency => 1.0 / _period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر البندول البسيط',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('الزمن الدوري: T = 2π √(L / g)'),
            const SizedBox(height: 14),
            Text('طول الخيط: ${_length.toStringAsFixed(2)} متر'),
            Slider(
              key: const ValueKey('simple-pendulum-length-slider'),
              min: 0.1,
              max: 2.0,
              divisions: 38,
              value: _length,
              label: '${_length.toStringAsFixed(2)} m',
              onChanged: (value) => setState(() => _length = value),
            ),
            const SizedBox(height: 8),
            Text('تسارع الجاذبية: ${_gravity.toStringAsFixed(1)} م/ث²'),
            Slider(
              key: const ValueKey('simple-pendulum-gravity-slider'),
              min: 1.0,
              max: 25.0,
              divisions: 240,
              value: _gravity,
              label: '${_gravity.toStringAsFixed(1)} m/s²',
              onChanged: (value) => setState(() => _gravity = value),
            ),
            const SizedBox(height: 10),
            Text(
              'زمن الدورة: ${_period.toStringAsFixed(2)} ثانية',
              key: const ValueKey('simple-pendulum-period'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'التردد: ${_frequency.toStringAsFixed(2)} هرتز',
              key: const ValueKey('simple-pendulum-frequency'),
            ),
            const SizedBox(height: 10),
            const Text(
              'في هذا النموذج المثالي لا تؤثر كتلة الثقل في الزمن الدوري؛ '
              'زيادة طول الخيط تطيل الدورة، وزيادة الجاذبية تقصّرها.',
            ),
            const SizedBox(height: 8),
            Text(
              'تقريب تعليمي للزوايا الصغيرة مع إهمال مقاومة الهواء والاحتكاك. '
              'لا يصف الحركة بدقة عند سعات التأرجح الكبيرة.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DensityLabSimulation extends StatefulWidget {
  const _DensityLabSimulation({super.key});

  @override
  State<_DensityLabSimulation> createState() => _DensityLabSimulationState();
}

class _DensityLabSimulationState extends State<_DensityLabSimulation> {
  double _mass = 100.0;
  double _volume = 100.0;

  double get _density => _mass / _volume;

  String get _buoyancyResult {
    if (_density < 1.0) return 'الجسم يطفو على الماء';
    if (_density > 1.0) return 'الجسم يغوص في الماء';
    return 'كثافة الجسم قريبة من كثافة الماء';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر الكثافة والطفو',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('الكثافة = الكتلة ÷ الحجم'),
            const SizedBox(height: 14),
            Text('كتلة الجسم: ' + _mass.toStringAsFixed(0) + ' غرام'),
            Slider(
              key: const ValueKey('density-lab-mass-slider'),
              min: 10,
              max: 500,
              divisions: 98,
              value: _mass,
              label: _mass.toStringAsFixed(0) + ' g',
              onChanged: (value) => setState(() => _mass = value),
            ),
            const SizedBox(height: 8),
            Text('حجم الجسم: ' + _volume.toStringAsFixed(0) + ' سم³'),
            Slider(
              key: const ValueKey('density-lab-volume-slider'),
              min: 10,
              max: 500,
              divisions: 98,
              value: _volume,
              label: _volume.toStringAsFixed(0) + ' cm³',
              onChanged: (value) => setState(() => _volume = value),
            ),
            const SizedBox(height: 10),
            Text(
              'الكثافة: ' + _density.toStringAsFixed(2) + ' غ/سم³',
              key: const ValueKey('density-lab-density'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              _buoyancyResult,
              key: const ValueKey('density-lab-buoyancy-result'),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'للمقارنة التعليمية تُستخدم كثافة الماء التقريبية 1 غ/سم³. '
              'قد يتغير الحكم في الحالات الواقعية بسبب شكل الجسم والهواء المحبوس '
              'والتوتر السطحي وحركة السائل.',
            ),
            const SizedBox(height: 8),
            Text(
              'النموذج يفترض جسماً متجانساً وحجماً ثابتاً، ولا يحاكي شكل الجسم '
              'أو مقاومة السائل أو تغير درجة الحرارة.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BoylesLawSimulation extends StatefulWidget {
  const _BoylesLawSimulation({super.key});

  @override
  State<_BoylesLawSimulation> createState() => _BoylesLawSimulationState();
}

class _BoylesLawSimulationState extends State<_BoylesLawSimulation> {
  static const double _initialPressure = 100.0;
  static const double _initialVolume = 1.0;
  double _volume = _initialVolume;

  double get _pressure =>
      _initialPressure * _initialVolume / _volume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر قانون بويل',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('P₁ × V₁ = P₂ × V₂'),
            const Text(
              'درجة الحرارة وكمية الغاز ثابتتان في هذا النموذج.',
            ),
            const SizedBox(height: 14),
            Text('حجم الغاز: ' + _volume.toStringAsFixed(2) + ' لتر'),
            Slider(
              key: const ValueKey('boyles-law-volume-slider'),
              min: 0.5,
              max: 2.0,
              divisions: 30,
              value: _volume,
              label: _volume.toStringAsFixed(2) + ' L',
              onChanged: (value) => setState(() => _volume = value),
            ),
            const SizedBox(height: 10),
            Text(
              'الضغط: ' + _pressure.toStringAsFixed(1) + ' كيلوباسكال',
              key: const ValueKey('boyles-law-pressure'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'الحالة المرجعية: 100 كيلوباسكال عند حجم 1.00 لتر.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'عند تقليل الحجم يزداد الضغط، وعند زيادة الحجم ينخفض الضغط.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'النموذج يفترض غازاً مثالياً في نظام مغلق ودرجة حرارة ثابتة؛ '
              'ولا يحاكي تغير الحرارة أو التكاثف أو السلوك الحقيقي عند الضغوط العالية.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WaveMotionSimulation extends StatefulWidget {
  const _WaveMotionSimulation({super.key});

  @override
  State<_WaveMotionSimulation> createState() => _WaveMotionSimulationState();
}

class _WaveMotionSimulationState extends State<_WaveMotionSimulation> {
  double _waveSpeed = 12.0;
  double _frequency = 4.0;

  double get _wavelength => _waveSpeed / _frequency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visibleCycles = (4.0 / _wavelength).clamp(0.25, 12.0).toDouble();
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر الموجات',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text('السرعة = التردد × الطول الموجي (v = f × λ)'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 100,
              child: CustomPaint(
                painter: _WaveformPainter(
                  color: theme.colorScheme.primary,
                  cycles: visibleCycles,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'سرعة انتشار الموجة: ' +
                  _waveSpeed.toStringAsFixed(1) +
                  ' م/ث',
            ),
            Slider(
              key: const ValueKey('wave-motion-speed-slider'),
              min: 2.0,
              max: 30.0,
              divisions: 56,
              value: _waveSpeed,
              label: _waveSpeed.toStringAsFixed(1) + ' m/s',
              onChanged: (value) => setState(() => _waveSpeed = value),
            ),
            const SizedBox(height: 8),
            Text(
              'التردد: ' + _frequency.toStringAsFixed(1) + ' هرتز',
            ),
            Slider(
              key: const ValueKey('wave-motion-frequency-slider'),
              min: 1.0,
              max: 10.0,
              divisions: 18,
              value: _frequency,
              label: _frequency.toStringAsFixed(1) + ' Hz',
              onChanged: (value) => setState(() => _frequency = value),
            ),
            const SizedBox(height: 10),
            Text(
              'الطول الموجي: ' + _wavelength.toStringAsFixed(2) + ' متر',
              key: const ValueKey('wave-motion-wavelength'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const Text(
              'عند ثبات الوسط تبقى سرعة الموجة ثابتة تقريباً؛ لذلك يؤدي '
              'رفع التردد إلى تقليل الطول الموجي.',
            ),
            const SizedBox(height: 8),
            Text(
              'نموذج موجة دورية مبسط. لا يحاكي التداخل أو التشتت أو فقد الطاقة '
              'أو تغير خصائص الوسط.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}





class _AcidBaseTitrationSimulation extends StatefulWidget {
  const _AcidBaseTitrationSimulation({super.key});

  @override
  State<_AcidBaseTitrationSimulation> createState() =>
      _AcidBaseTitrationSimulationState();
}

class _AcidBaseTitrationSimulationState
    extends State<_AcidBaseTitrationSimulation> {
  double _acidConcentration = 0.1;
  double _acidVolume = 0.05;
  double _baseConcentration = 0.1;
  double _baseVolume = 0.04;

  double get _acidMoles => _acidConcentration * _acidVolume;
  double get _baseMoles => _baseConcentration * _baseVolume;
  double get _totalVolume => _acidVolume + _baseVolume;
  double get _equivalenceVolume => _acidMoles / _baseConcentration;
  double get _excessMoles => (_acidMoles - _baseMoles).abs();

  double get _pH {
    final difference = _acidMoles - _baseMoles;
    if (difference.abs() < 1e-10) return 7.0;
    final excessIonConcentration = _excessMoles / _totalVolume;
    final negativeLog = -math.log(excessIonConcentration) / math.ln10;
    return difference > 0 ? negativeLog : 14.0 - negativeLog;
  }

  String get _classification {
    final difference = _acidMoles - _baseMoles;
    if (difference > 1e-10) return 'المحلول حمضي: الحمض في فائض';
    if (difference < -1e-10) return 'المحلول قاعدي: القاعدة في فائض';
    return 'نقطة التكافؤ: تعادل مولات الحمض والقاعدة';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر المعايرة الحمضية–القاعدية',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'عاير حمضاً قوياً أحادي البروتون بقاعدة قوية أحادية '
              'الهيدروكسيد، وراقب تغيّر pH مع إضافة القاعدة.',
            ),
            const SizedBox(height: 12),
            Text(
              'تركيز الحمض: ${_acidConcentration.toStringAsFixed(2)} مول/لتر',
            ),
            Slider(
              key: const ValueKey('titration-acid-concentration-slider'),
              min: 0.05,
              max: 0.5,
              divisions: 9,
              value: _acidConcentration,
              label: '${_acidConcentration.toStringAsFixed(2)} M',
              onChanged: (value) =>
                  setState(() => _acidConcentration = value),
            ),
            const SizedBox(height: 4),
            Text('حجم الحمض: ${(_acidVolume * 1000).toStringAsFixed(0)} مل'),
            Slider(
              key: const ValueKey('titration-acid-volume-slider'),
              min: 0.01,
              max: 0.1,
              divisions: 18,
              value: _acidVolume,
              label: '${(_acidVolume * 1000).toStringAsFixed(0)} mL',
              onChanged: (value) => setState(() => _acidVolume = value),
            ),
            const SizedBox(height: 4),
            Text(
              'تركيز القاعدة: '
              '${_baseConcentration.toStringAsFixed(2)} مول/لتر',
            ),
            Slider(
              key: const ValueKey('titration-base-concentration-slider'),
              min: 0.05,
              max: 0.5,
              divisions: 9,
              value: _baseConcentration,
              label: '${_baseConcentration.toStringAsFixed(2)} M',
              onChanged: (value) =>
                  setState(() => _baseConcentration = value),
            ),
            const SizedBox(height: 4),
            Text(
              'حجم القاعدة المضاف: '
              '${(_baseVolume * 1000).toStringAsFixed(0)} مل',
            ),
            Slider(
              key: const ValueKey('titration-base-volume-slider'),
              min: 0,
              max: 0.12,
              divisions: 24,
              value: _baseVolume,
              label: '${(_baseVolume * 1000).toStringAsFixed(0)} mL',
              onChanged: (value) => setState(() => _baseVolume = value),
            ),
            const Divider(height: 24),
            Text(
              'كمية الحمض: ${(_acidMoles * 1000).toStringAsFixed(2)} ملي مول',
              key: const ValueKey('titration-acid-moles'),
            ),
            Text(
              'كمية القاعدة: ${(_baseMoles * 1000).toStringAsFixed(2)} ملي مول',
              key: const ValueKey('titration-base-moles'),
            ),
            Text(
              'حجم القاعدة عند التكافؤ: '
              '${(_equivalenceVolume * 1000).toStringAsFixed(1)} مل',
              key: const ValueKey('titration-equivalence-volume'),
            ),
            const SizedBox(height: 12),
            Text(
              'قيمة pH الحالية: ${_pH.toStringAsFixed(2)}',
              key: const ValueKey('titration-ph-result'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (_pH / 14.0).clamp(0.0, 1.0).toDouble(),
              minHeight: 10,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 8),
            Text(
              _classification,
              key: const ValueKey('titration-classification'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'عند التكافؤ: n الحمض = n القاعدة، أي '
              'CₐVₐ = CᵦVᵦ. قبل التكافؤ يُحسب pH من فائض H⁺، '
              'وبعده من فائض OH⁻، وعند التكافؤ يكون pH≈7 عند 25°C.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'يفترض النموذج تأيناً كاملاً، وتفاعلاً بنسبة 1:1، '
              'وحجومًا قابلة للجمع، ونهمل معاملات النشاط وتأثيرات '
              'الحرارة والتخفيف غير المثالي.',
              key: const ValueKey('titration-model-assumptions'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _MolarityDilutionSimulation extends StatefulWidget {
  const _MolarityDilutionSimulation({super.key});

  @override
  State<_MolarityDilutionSimulation> createState() =>
      _MolarityDilutionSimulationState();
}

class _MolarityDilutionSimulationState
    extends State<_MolarityDilutionSimulation> {
  double _soluteMoles = 0.5;
  double _initialVolume = 1.0;
  double _addedSolvent = 1.0;

  double get _initialConcentration => _soluteMoles / _initialVolume;
  double get _finalVolume => _initialVolume + _addedSolvent;
  double get _finalConcentration => _soluteMoles / _finalVolume;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'مختبر المولارية والتخفيف',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            const Text(
              'حدّد كمية المذاب وحجم المحلول الأصلي، ثم أضف المذيب '
              'لملاحظة انخفاض التركيز مع زيادة الحجم.',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 130,
              width: double.infinity,
              child: CustomPaint(
                key: const ValueKey('molarity-dilution-beaker'),
                painter: _MolarityBeakerPainter(
                  color: theme.colorScheme.primary,
                  fillFraction: (_finalVolume / 4.0).clamp(0.0, 1.0).toDouble(),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'كمية المذاب: ${_soluteMoles.toStringAsFixed(1)} مول',
            ),
            Slider(
              key: const ValueKey('molarity-solute-slider'),
              min: 0.1,
              max: 2.0,
              divisions: 19,
              value: _soluteMoles,
              label: '${_soluteMoles.toStringAsFixed(1)} mol',
              onChanged: (value) => setState(() => _soluteMoles = value),
            ),
            const SizedBox(height: 4),
            Text(
              'حجم المحلول الأصلي: '
              '${_initialVolume.toStringAsFixed(1)} لتر',
            ),
            Slider(
              key: const ValueKey('molarity-initial-volume-slider'),
              min: 0.5,
              max: 2.0,
              divisions: 15,
              value: _initialVolume,
              label: '${_initialVolume.toStringAsFixed(1)} L',
              onChanged: (value) => setState(() => _initialVolume = value),
            ),
            const SizedBox(height: 4),
            Text(
              'المذيب المضاف: ${_addedSolvent.toStringAsFixed(1)} لتر',
            ),
            Slider(
              key: const ValueKey('molarity-added-solvent-slider'),
              min: 0,
              max: 2.0,
              divisions: 20,
              value: _addedSolvent,
              label: '${_addedSolvent.toStringAsFixed(1)} L',
              onChanged: (value) => setState(() => _addedSolvent = value),
            ),
            const Divider(height: 24),
            Text(
              'التركيز قبل التخفيف: '
              '${_initialConcentration.toStringAsFixed(2)} مول/لتر',
              key: const ValueKey('molarity-initial-concentration'),
              style: theme.textTheme.titleMedium,
            ),
            Text(
              'الحجم النهائي: ${_finalVolume.toStringAsFixed(2)} لتر',
              key: const ValueKey('molarity-final-volume'),
            ),
            Text(
              'التركيز بعد التخفيف: '
              '${_finalConcentration.toStringAsFixed(2)} مول/لتر',
              key: const ValueKey('molarity-final-concentration'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'C = n ÷ V      ،      C₁V₁ = C₂V₂',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'يفترض النموذج أن حجم المحلول النهائي يساوي مجموع الحجم '
              'الأصلي والمذيب المضاف، وأن المذاب لا يتفاعل ولا يُفقد أثناء '
              'التخفيف. المولارية هي عدد مولات المذاب لكل لتر من المحلول.',
              key: const ValueKey('molarity-model-assumptions'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _MolarityBeakerPainter extends CustomPainter {
  const _MolarityBeakerPainter({
    required this.color,
    required this.fillFraction,
  });

  final Color color;
  final double fillFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || size.width < 56 || size.height < 36) return;
    const left = 24.0;
    const right = 108.0;
    const top = 12.0;
    const bottom = 116.0;
    final beakerWidth =
        (right - left).clamp(0.0, size.width - 48.0).toDouble();
    final beakerLeft = (size.width - beakerWidth) / 2;
    final beakerRight = beakerLeft + beakerWidth;
    const innerTop = top + 9;
    const innerBottom = bottom - 7;
    final innerHeight = innerBottom - innerTop;
    final liquidTop =
        innerBottom - innerHeight * fillFraction.clamp(0.0, 1.0).toDouble();
    final glassPath = Path()
      ..moveTo(beakerLeft, top)
      ..lineTo(beakerLeft + 7, bottom - 7)
      ..quadraticBezierTo(
        beakerLeft + 9,
        bottom,
        beakerLeft + 18,
        bottom,
      )
      ..lineTo(beakerRight - 18, bottom)
      ..quadraticBezierTo(
        beakerRight - 9,
        bottom,
        beakerRight - 7,
        bottom - 7,
      )
      ..lineTo(beakerRight, top);
    final liquidPath = Path()
      ..moveTo(beakerLeft + 9, liquidTop)
      ..lineTo(beakerLeft + 17, innerBottom)
      ..lineTo(beakerRight - 17, innerBottom)
      ..lineTo(beakerRight - 9, liquidTop)
      ..close();
    final outline = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    final liquid = Paint()
      ..color = color.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill;
    final surface = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    canvas.drawPath(liquidPath, liquid);
    canvas.drawPath(glassPath, outline);
    canvas.drawLine(
      Offset(beakerLeft + 9, liquidTop),
      Offset(beakerRight - 9, liquidTop),
      surface,
    );
    canvas.drawLine(
      Offset(beakerLeft - 3, top),
      Offset(beakerRight + 3, top),
      outline,
    );
  }

  @override
  bool shouldRepaint(covariant _MolarityBeakerPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.fillFraction != fillFraction;
}

class _NewtonSecondLawSimulation extends StatefulWidget {
  const _NewtonSecondLawSimulation({super.key});

  @override
  State<_NewtonSecondLawSimulation> createState() =>
      _NewtonSecondLawSimulationState();
}

class _NewtonSecondLawSimulationState
    extends State<_NewtonSecondLawSimulation> {
  double _force = 20.0;
  double _mass = 5.0;
  double _time = 4.0;

  double get _acceleration => _force / _mass;
  double get _finalVelocity => _acceleration * _time;
  double get _displacement => 0.5 * _acceleration * _time * _time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('مختبر قانون نيوتن الثاني',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
              'غيّر القوة المحصلة وكتلة الجسم والزمن، ثم راقب أثرها '
              'في التسارع والسرعة والإزاحة.',
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 104,
              width: double.infinity,
              child: CustomPaint(
                key: const ValueKey('newtons-second-law-force-diagram'),
                painter: _NewtonForceDiagramPainter(
                  color: theme.colorScheme.primary,
                  force: _force,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text('القوة المحصلة: ${_force.toStringAsFixed(0)} نيوتن'),
            Slider(
              key: const ValueKey('newtons-force-slider'),
              min: 0,
              max: 100,
              divisions: 20,
              value: _force,
              label: '${_force.toStringAsFixed(0)} N',
              onChanged: (value) => setState(() => _force = value),
            ),
            const SizedBox(height: 4),
            Text('الكتلة: ${_mass.toStringAsFixed(0)} كغ'),
            Slider(
              key: const ValueKey('newtons-mass-slider'),
              min: 1,
              max: 20,
              divisions: 19,
              value: _mass,
              label: '${_mass.toStringAsFixed(0)} kg',
              onChanged: (value) => setState(() => _mass = value),
            ),
            const SizedBox(height: 4),
            Text('الزمن: ${_time.toStringAsFixed(1)} ثانية'),
            Slider(
              key: const ValueKey('newtons-time-slider'),
              min: 0,
              max: 10,
              divisions: 20,
              value: _time,
              label: '${_time.toStringAsFixed(1)} s',
              onChanged: (value) => setState(() => _time = value),
            ),
            const Divider(height: 24),
            Text(
              'قانون نيوتن الثاني: F = m × a',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'التسارع: ${_acceleration.toStringAsFixed(2)} م/ث²',
              key: const ValueKey('newtons-acceleration-result'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'السرعة النهائية: ${_finalVelocity.toStringAsFixed(2)} م/ث',
              key: const ValueKey('newtons-final-velocity-result'),
            ),
            Text(
              'الإزاحة: ${_displacement.toStringAsFixed(2)} متر',
              key: const ValueKey('newtons-displacement-result'),
            ),
            const SizedBox(height: 8),
            Text(
              'a = F ÷ m     ،     v = a × t     ،     s = ½ × a × t²',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'نموذج تعليمي لجسم يبدأ من السكون وتؤثر فيه قوة محصلة ثابتة '
              'على خط مستقيم. نهمل الاحتكاك ومقاومة الهواء وتغير الكتلة.',
              style: theme.textTheme.bodySmall,
              key: const ValueKey('newtons-model-assumptions'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewtonForceDiagramPainter extends CustomPainter {
  const _NewtonForceDiagramPainter({
    required this.color,
    required this.force,
  });

  final Color color;
  final double force;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final centerY = size.height * 0.60;
    final block = Rect.fromCenter(
      center: Offset(size.width * 0.28, centerY - 18),
      width: 54,
      height: 36,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    canvas.drawLine(
      Offset(12, centerY + 1),
      Offset(size.width - 12, centerY + 1),
      paint,
    );
    canvas.drawRect(block, fill);
    canvas.drawRect(block, paint);
    final start = Offset(block.right + 8, block.center.dy);
    final arrowLength = 18 + (force / 100) * (size.width * 0.48);
    final end = Offset(
      (start.dx + arrowLength).clamp(start.dx, size.width - 20).toDouble(),
      start.dy,
    );
    canvas.drawLine(start, end, paint);
    final arrowHead = Path()
      ..moveTo(end.dx - 10, end.dy - 7)
      ..lineTo(end.dx, end.dy)
      ..lineTo(end.dx - 10, end.dy + 7);
    canvas.drawPath(arrowHead, paint);
  }

  @override
  bool shouldRepaint(covariant _NewtonForceDiagramPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.force != force;
}

class _SeriesParallelCircuitSimulation extends StatefulWidget {
  const _SeriesParallelCircuitSimulation({super.key});

  @override
  State<_SeriesParallelCircuitSimulation> createState() =>
      _SeriesParallelCircuitSimulationState();
}

class _SeriesParallelCircuitSimulationState
    extends State<_SeriesParallelCircuitSimulation> {
  double _voltage = 12.0;
  double _resistanceOne = 10.0;
  double _resistanceTwo = 20.0;
  bool _parallel = false;

  double get _equivalentResistance => _parallel
      ? (_resistanceOne * _resistanceTwo) /
          (_resistanceOne + _resistanceTwo)
      : _resistanceOne + _resistanceTwo;

  double get _totalCurrent => _voltage / _equivalentResistance;

  double get _firstBranchCurrent =>
      _parallel ? _voltage / _resistanceOne : _totalCurrent;

  double get _secondBranchCurrent =>
      _parallel ? _voltage / _resistanceTwo : _totalCurrent;

  double get _firstResistorVoltage =>
      _parallel ? _voltage : _totalCurrent * _resistanceOne;

  double get _secondResistorVoltage =>
      _parallel ? _voltage : _totalCurrent * _resistanceTwo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('مختبر الدوائر الكهربائية', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
              'قارن بين التوصيل على التوالي والتوازي باستخدام مقاومتين '
              'ومصدر جهد مستمر مثالي.',
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              key: const ValueKey('series-parallel-mode-control'),
              segments: const [
                ButtonSegment<bool>(
                  value: false,
                  label: Text('توالي'),
                  icon: Icon(Icons.linear_scale),
                ),
                ButtonSegment<bool>(
                  value: true,
                  label: Text('توازي'),
                  icon: Icon(Icons.call_split),
                ),
              ],
              selected: {_parallel},
              onSelectionChanged: (selection) {
                setState(() => _parallel = selection.first);
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 128,
              width: double.infinity,
              child: CustomPaint(
                key: const ValueKey('series-parallel-circuit-diagram'),
                painter: _CircuitDiagramPainter(
                  color: theme.colorScheme.primary,
                  parallel: _parallel,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text('جهد المصدر: ${_voltage.toStringAsFixed(0)} فولت'),
            Slider(
              key: const ValueKey('series-parallel-voltage-slider'),
              min: 1,
              max: 24,
              divisions: 23,
              value: _voltage,
              label: '${_voltage.toStringAsFixed(0)} V',
              onChanged: (value) => setState(() => _voltage = value),
            ),
            const SizedBox(height: 4),
            Text('المقاومة الأولى: ${_resistanceOne.toStringAsFixed(0)} أوم'),
            Slider(
              key: const ValueKey('series-parallel-resistance-one-slider'),
              min: 5,
              max: 100,
              divisions: 19,
              value: _resistanceOne,
              label: '${_resistanceOne.toStringAsFixed(0)} Ω',
              onChanged: (value) =>
                  setState(() => _resistanceOne = value),
            ),
            const SizedBox(height: 4),
            Text('المقاومة الثانية: ${_resistanceTwo.toStringAsFixed(0)} أوم'),
            Slider(
              key: const ValueKey('series-parallel-resistance-two-slider'),
              min: 5,
              max: 100,
              divisions: 19,
              value: _resistanceTwo,
              label: '${_resistanceTwo.toStringAsFixed(0)} Ω',
              onChanged: (value) =>
                  setState(() => _resistanceTwo = value),
            ),
            const Divider(height: 24),
            Text(
              _parallel
                  ? 'Rₑq = (R₁ × R₂) ÷ (R₁ + R₂)'
                  : 'Rₑq = R₁ + R₂',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'المقاومة المكافئة: ${_equivalentResistance.toStringAsFixed(2)} أوم',
              key: const ValueKey('series-parallel-equivalent-resistance'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'التيار الكلي: ${_totalCurrent.toStringAsFixed(3)} أمبير',
              key: const ValueKey('series-parallel-total-current'),
            ),
            const SizedBox(height: 8),
            Text(
              'الفرع الأول: ${_firstBranchCurrent.toStringAsFixed(3)} أمبير '
              '، والجهد عليه ${_firstResistorVoltage.toStringAsFixed(2)} فولت',
              key: const ValueKey('series-parallel-first-branch'),
            ),
            Text(
              'الفرع الثاني: ${_secondBranchCurrent.toStringAsFixed(3)} أمبير '
              '، والجهد عليه ${_secondResistorVoltage.toStringAsFixed(2)} فولت',
              key: const ValueKey('series-parallel-second-branch'),
            ),
            const SizedBox(height: 8),
            Text(
              _parallel
                  ? 'في التوازي يكون الجهد متساوياً على كل فرع، ويتوزع التيار '
                      'بين الفروع، وتكون المقاومة المكافئة أقل من كل مقاومة فرعية.'
                  : 'في التوالي يمر التيار نفسه في المقاومتين، ويتوزع جهد المصدر '
                      'بينهما، وتساوي المقاومة المكافئة مجموع المقاومتين.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(
              'نموذج حسابي لدائرة تيار مستمر مثالية بمقاومتين فقط. لا يحاكي '
              'مقاومة الأسلاك أو مقاومة المصدر الداخلية أو تغير الحرارة. '
              'لا توصل الدائرة عملياً بمصدر كهربائي منزلي.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircuitDiagramPainter extends CustomPainter {
  const _CircuitDiagramPainter({
    required this.color,
    required this.parallel,
  });

  final Color color;
  final bool parallel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final wire = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final resistor = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final left = 18.0;
    final right = size.width - 18.0;
    final top = 16.0;
    final bottom = size.height - 16.0;
    final middle = size.height / 2;

    if (!parallel) {
      final first = size.width * 0.40;
      final second = size.width * 0.70;
      canvas.drawLine(Offset(left, top), Offset(first - 23, top), wire);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(first, top),
          width: 46,
          height: 24,
        ),
        resistor,
      );
      canvas.drawLine(Offset(first + 23, top), Offset(second - 23, top), wire);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(second, top),
          width: 46,
          height: 24,
        ),
        resistor,
      );
      canvas.drawLine(Offset(second + 23, top), Offset(right, top), wire);
      canvas.drawLine(Offset(right, top), Offset(right, bottom), wire);
      canvas.drawLine(Offset(right, bottom), Offset(left, bottom), wire);
      canvas.drawLine(Offset(left, top), Offset(left, middle - 9), wire);
      canvas.drawLine(Offset(left, middle + 9), Offset(left, bottom), wire);
      canvas.drawLine(Offset(left - 8, middle - 7), Offset(left + 8, middle - 7), wire);
      canvas.drawLine(Offset(left - 5, middle + 5), Offset(left + 5, middle + 5), wire);
    } else {
      final first = size.width * 0.40;
      final second = size.width * 0.70;
      canvas.drawLine(Offset(left, top), Offset(right, top), wire);
      canvas.drawLine(Offset(right, top), Offset(right, bottom), wire);
      canvas.drawLine(Offset(right, bottom), Offset(left, bottom), wire);
      canvas.drawLine(Offset(left, top), Offset(left, middle - 9), wire);
      canvas.drawLine(Offset(left, middle + 9), Offset(left, bottom), wire);
      canvas.drawLine(Offset(left - 8, middle - 7), Offset(left + 8, middle - 7), wire);
      canvas.drawLine(Offset(left - 5, middle + 5), Offset(left + 5, middle + 5), wire);
      for (final branch in [first, second]) {
        canvas.drawLine(Offset(branch, top), Offset(branch, middle - 20), wire);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(branch, middle),
            width: 30,
            height: 40,
          ),
          resistor,
        );
        canvas.drawLine(Offset(branch, middle + 20), Offset(branch, bottom), wire);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CircuitDiagramPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.parallel != parallel;
}

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter({
    required this.color,
    required this.cycles,
  });

  final Color color;
  final double cycles;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final centerY = size.height / 2;
    final baselinePaint = Paint()
      ..color = color.withAlpha(80)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      baselinePaint,
    );

    final wavePaint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path();
    final amplitude = size.height * 0.32;
    const samples = 160;
    for (var index = 0; index <= samples; index++) {
      final fraction = index / samples;
      final x = size.width * fraction;
      final phase = 2 * math.pi * cycles * fraction;
      final y = centerY - amplitude * math.sin(phase);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, wavePaint);
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.cycles != cycles;
}

class _ProtectedImage extends StatefulWidget {
  const _ProtectedImage({required this.assetId, required this.altText, required this.media});
  final String assetId;
  final String altText;
  final MediaService media;

  @override
  State<_ProtectedImage> createState() => _ProtectedImageState();
}

class _ProtectedImageState extends State<_ProtectedImage> {
  late Future<MediaStreamAccess?> _access;

  @override
  void initState() {
    super.initState();
    _access = widget.assetId.isEmpty
        ? Future<MediaStreamAccess?>.value(null)
        : widget.media.resolveStreamAccess(widget.assetId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MediaStreamAccess?>(
      future: _access,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError || snapshot.data == null) {
          return Card(child: ListTile(
            leading: const Icon(Icons.broken_image_outlined),
            title: Text(widget.altText.isEmpty ? 'الصورة غير متاحة' : widget.altText),
          ));
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(
            snapshot.data!.streamUrl,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Card(child: ListTile(
              leading: const Icon(Icons.broken_image_outlined),
              title: Text(widget.altText.isEmpty ? 'تعذر تحميل الصورة' : widget.altText),
            )),
          ),
        );
      },
    );
  }
}

class _VocabularyConceptCard extends StatelessWidget {
  const _VocabularyConceptCard({
    required this.academyId,
    required this.courseId,
    required this.enrollmentId,
    required this.concept,
    required this.locales,
    required this.media,
  });

  final String academyId;
  final String courseId;
  final String? enrollmentId;
  final Map<String, dynamic> concept;
  final List<String> locales;
  final MediaService media;

  String _value(dynamic value, String locale) =>
      localizedCourseValue(value, [locale], fallback: '');

  String _languageName(String locale) {
    const names = {'ar': 'العربية', 'tr': 'التركية', 'en': 'الإنجليزية'};
    return names[locale.split('-').first.toLowerCase()] ?? locale;
  }

  Future<void> _setProgress(BuildContext context, String locale, String status) async {
    final enrollment = enrollmentId;
    if (enrollment == null || enrollment.isEmpty) return;
    final token = await AuthService().ensureAccessToken();
    if (token == null || token.isEmpty) return;
    try {
      final conceptUuid = concept['id']?.toString() ?? '';
      final uri = Uri.parse(
        apiBaseUrl + '/api/v1/learning/enrollments/' + Uri.encodeComponent(enrollment) +
        '/academies/' + Uri.encodeComponent(academyId) +
        '/courses/' + Uri.encodeComponent(courseId) +
        '/concepts/' + Uri.encodeComponent(conceptUuid) + '/progress',
      );
      final response = await http.put(
        uri,
        headers: {
          'Authorization': 'Bearer ' + token,
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'locale': locale, 'status': status}),
      ).timeout(const Duration(seconds: 20));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(response.statusCode == 200
            ? 'تم حفظ تقدم ' + _languageName(locale) + '.'
            : 'تعذر حفظ تقدم المفردة (HTTP ' + response.statusCode.toString() + ').'),
      ));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(error.toString().replaceFirst('Exception: ', '')),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = (concept['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList(growable: false);
    final imageId = concept['imageAssetId']?.toString() ?? '';
    final title = concept['conceptId']?.toString() ?? concept['id']?.toString() ?? 'مفهوم';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.translate),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              ],
            ),
            if (imageId.isNotEmpty) ...[
              const SizedBox(height: 12),
              _ProtectedImage(assetId: imageId, altText: title, media: media),
            ],
            for (final locale in locales) ...[
              const Divider(height: 24),
              Text(_languageName(locale), style: Theme.of(context).textTheme.labelLarge),
              for (final entry in entries.where((item) =>
                  (item['locale']?.toString() ?? '').toLowerCase() == locale.toLowerCase())) ...[
                const SizedBox(height: 5),
                Text(entry['lemma']?.toString() ?? '',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                if (entry['transliteration'] != null) Text('النقل الصوتي: ' + entry['transliteration'].toString()),
                if (entry['ipa'] != null) Text('IPA: ' + entry['ipa'].toString()),
                if (entry['partOfSpeech'] != null) Text('النوع: ' + entry['partOfSpeech'].toString()),
                Text(_value(entry['definitions'], locale)),
                if ((entry['synonyms'] as List? ?? const []).isNotEmpty)
                  Text('مرادفات: ' + (entry['synonyms'] as List).join('، ')),
                _PronunciationButton(entry: entry, media: media),
                if (enrollmentId != null)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Wrap(
                      spacing: 6,
                      children: [
                        TextButton(
                          onPressed: () => _setProgress(context, locale, 'learning'),
                          child: const Text('أتعلمها'),
                        ),
                        TextButton(
                          onPressed: () => _setProgress(context, locale, 'mastered'),
                          child: const Text('أتقنتها'),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PronunciationButton extends StatelessWidget {
  const _PronunciationButton({required this.entry, required this.media});
  final Map<String, dynamic> entry;
  final MediaService media;

  @override
  Widget build(BuildContext context) {
    final id = entry['pronunciationAssetId']?.toString() ?? '';
    if (id.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        onPressed: () async {
          try {
            final access = await media.resolveStreamAccess(id);
            if (!context.mounted) return;
            await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => AudioPlayerPage(
                title: entry['lemma']?.toString() ?? 'النطق',
                streamUrl: access.streamUrl,
                accessToken: access.mediaAccessToken,
              ),
            ));
          } catch (error) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(error.toString().replaceFirst('Exception: ', '')),
            ));
          }
        },
        icon: const Icon(Icons.volume_up_outlined),
        label: const Text('استمع إلى النطق'),
      ),
    );
  }
}

class _FlashcardDeck extends StatefulWidget {
  const _FlashcardDeck({required this.cards, required this.locales});
  final List<Map<String, dynamic>> cards;
  final List<String> locales;

  @override
  State<_FlashcardDeck> createState() => _FlashcardDeckState();
}

class _FlashcardDeckState extends State<_FlashcardDeck> {
  final Set<int> _revealed = <int>{};
  String _localized(dynamic value) =>
      localizedCourseValue(value, widget.locales, fallback: value?.toString() ?? '');

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < widget.cards.length; i++)
          Card(
            child: InkWell(
              onTap: () => setState(() {
                if (!_revealed.add(i)) _revealed.remove(i);
              }),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_revealed.contains(i) ? 'الإجابة' : 'البطاقة ' + (i + 1).toString()),
                    const SizedBox(height: 8),
                    Text(
                      _localized(_revealed.contains(i)
                          ? widget.cards[i]['back'] ?? widget.cards[i]['answer']
                          : widget.cards[i]['front'] ?? widget.cards[i]['question']),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(_revealed.contains(i) ? 'اضغط لإخفاء الإجابة' : 'اضغط لعرض الإجابة'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AudioPlayerPage extends StatefulWidget {
  const AudioPlayerPage({
    required this.title,
    required this.streamUrl,
    this.accessToken,
    super.key,
  });

  final String title;
  final String streamUrl;
  final String? accessToken;

  @override
  State<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends State<AudioPlayerPage> {
  VideoPlayerController? _controller;
  String? _error;
  late final Future<void> _initialized;

  @override
  void initState() {
    super.initState();
    final uri = Uri.tryParse(widget.streamUrl);
    if (uri == null || !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      _error = 'رابط الملف الصوتي غير صالح.';
      _initialized = Future<void>.value();
      return;
    }
    final headers = <String, String>{};
    if (widget.accessToken?.isNotEmpty == true) {
      headers['Authorization'] = 'Bearer ' + widget.accessToken!;
    }
    final controller = VideoPlayerController.networkUrl(uri, httpHeaders: headers);
    _controller = controller;
    _initialized = controller.initialize().then((_) {
      if (mounted) setState(() {});
    }).catchError((Object error) {
      if (mounted) setState(() => _error = error.toString());
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  String _time(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return minutes + ':' + seconds;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: FutureBuilder<void>(
          future: _initialized,
          builder: (context, snapshot) {
            final controller = _controller;
            if (_error != null) return Center(child: Text('تعذر تشغيل الصوت: ' + _error!));
            if (snapshot.connectionState != ConnectionState.done ||
                controller == null || !controller.value.isInitialized) {
              return const Center(child: CircularProgressIndicator());
            }
            final value = controller.value;
            final durationMs = value.duration.inMilliseconds;
            final positionMs = value.position.inMilliseconds.clamp(0, durationMs);
            return Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.graphic_eq, size: 88),
                  const SizedBox(height: 20),
                  Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 24),
                  Slider(
                    min: 0,
                    max: durationMs <= 0 ? 1 : durationMs.toDouble(),
                    value: durationMs <= 0 ? 0 : positionMs.toDouble(),
                    onChanged: durationMs <= 0
                        ? null
                        : (position) => controller.seekTo(
                              Duration(milliseconds: position.round()),
                            ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [Text(_time(value.position)), Text(_time(value.duration))],
                  ),
                  const SizedBox(height: 20),
                  IconButton.filled(
                    iconSize: 48,
                    onPressed: () async {
                      if (controller.value.isPlaying) {
                        await controller.pause();
                      } else {
                        await controller.play();
                      }
                      if (mounted) setState(() {});
                    },
                    icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
