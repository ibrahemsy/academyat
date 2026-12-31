import 'dart:convert';

import 'package:flutter/material.dart';
import '../../core/course_locale_profile.dart';

/// Structured editor for lesson blocks. Keeps the lesson document as JSON while
/// giving instructors field-based controls for the most common block types.
class LessonBlocksEditor extends StatelessWidget {
  const LessonBlocksEditor({
    required this.value,
    required this.onChanged,
    this.locales = const ['ar', 'tr', 'en'],
    super.key,
  });

  final String value;
  final ValueChanged<String> onChanged;

  /// Locale codes exposed by the academy's language profile. The default
  /// matches the Arabic → Turkish learning profile with English as bridge.
  final List<String> locales;

  String _localeLabel(String locale, String fieldLabel) {
    const names = <String, String>{
      'ar': 'بالعربية',
      'tr': 'بالتركية',
      'en': 'بالإنجليزية',
      'fr': 'بالفرنسية',
      'de': 'بالألمانية',
      'es': 'بالإسبانية',
      'it': 'بالإيطالية',
      'ru': 'بالروسية',
      'zh': 'بالصينية',
      'ja': 'باليابانية',
      'ko': 'بالكورية',
      'fa': 'بالفارسية',
      'ur': 'بالأردية',
    };
    final baseLanguage = locale.split('-').first.toLowerCase();
    final name = names[baseLanguage] ?? '($locale)';
    return '$fieldLabel $name';
  }

  List<_BlockFieldSpec> _localizedFields(String path, String label) {
    final uniqueLocales = <String, String>{};
    for (final rawLocale in locales) {
      final locale = rawLocale.trim();
      if (locale.isNotEmpty) {
        uniqueLocales.putIfAbsent(locale.toLowerCase(), () => locale);
      }
    }
    return uniqueLocales.values
        .map((locale) => _BlockFieldSpec(
              '$path.$locale',
              _localeLabel(locale, label),
              multiline: true,
            ))
        .toList();
  }

  List<Map<String, dynamic>>? _decodeBlocks() {
    try {
      final decoded = jsonDecode(value.isEmpty ? '[]' : value);
      if (decoded is! List || decoded.any((item) => item is! Map)) return null;
      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      return null;
    }
  }

  String _blockTitle(Map<String, dynamic> block) {
    final type = block['type']?.toString() ?? 'unknown';
    const titles = <String, String>{
      'text': 'نص متعدد اللغات',
      'rich_text': 'نص منسق',
      'heading': 'عنوان',
      'quote': 'اقتباس',
      'image': 'صورة',
      'diagram': 'مخطط أو رسم توضيحي',
      'flashcards': 'بطاقات تعليمية',
      'audio': 'تسجيل صوتي',
      'audio_text': 'صوت مع نص وتوقيت',
      'video': 'فيديو',
      'pdf': 'ملف PDF',
      'file': 'ملف مرفق',
      'dialogue': 'حوار',
      'vocabulary_card': 'بطاقة مفردة أو مفهوم',
      'spreadsheet_exercise': 'تمرين جدول بيانات',
      'code': 'كود برمجي',
      'code_exercise': 'تمرين برمجي',
      'formula': 'معادلة',
      'table': 'جدول',
      'experiment': 'تجربة / مختبر علمي',
      'interactive_activity': 'نشاط تفاعلي',
      'quiz_ref': 'اختبار مرتبط',
      'callout': 'ملاحظة أو تنبيه',
    };
    return titles[type] ?? 'كتلة: ' + type;
  }

  String _blockSummary(Map<String, dynamic> block) {
    final type = block['type']?.toString() ?? '';
    final text = block['text'];
    if (text is Map) {
      final localized = localizedCourseValue(text, locales).trim();
      if (localized.isNotEmpty) return localized;
    } else if (text is String && text.trim().isNotEmpty) {
      return text.trim();
    }

    if (type == 'experiment') {
      final title = localizedCourseValue(block['title'], locales).trim();
      if (title.isNotEmpty) return title;
      final objective = localizedCourseValue(block['objective'], locales).trim();
      if (objective.isNotEmpty) return objective;
    }

    for (final key in const [
      'assetId',
      'audioAssetId',
      'conceptId',
      'assessmentId',
      'workbookAssetId',
      'expression',
      'activityKind',
      'language',
    ]) {
      final item = block[key]?.toString().trim() ?? '';
      if (item.isNotEmpty) return key + ': ' + item;
    }
    if (type == 'dialogue' && block['turns'] is List) {
      return (block['turns'] as List).length.toString() + ' مداخلة';
    }
    if (type == 'audio_text' && block['segments'] is List) {
      return (block['segments'] as List).length.toString() + ' مقطعاً';
    }
    if (type == 'table' && block['rows'] is List) {
      return (block['rows'] as List).length.toString() + ' صفاً';
    }
    return 'اضغط تحرير لإضافة التفاصيل.';
  }

  List<_BlockFieldSpec> _fieldsFor(Map<String, dynamic> block) {
    switch (block['type']?.toString()) {
      case 'text':
      case 'rich_text':
      case 'heading':
      case 'quote':
        return _localizedFields('text', 'النص');
      case 'callout':
        return [
          ..._localizedFields('text', 'نص التنبيه'),
          const _BlockFieldSpec('calloutTone', 'نوع التنبيه (info / tip / warning / success)'),
        ];
      case 'image':
      case 'diagram':
        return [
          const _BlockFieldSpec('assetId', 'معرّف الصورة أو المخطط assetId'),
          ..._localizedFields('altText', 'وصف الصورة'),
        ];
      case 'flashcards':
        return const [
          _BlockFieldSpec('assetIds', 'معرّفات الصور المرتبطة بالبطاقات (JSON)', json: true, multiline: true),
        ];
      case 'audio':
        return const [
          _BlockFieldSpec('assetId', 'معرّف الملف الصوتي assetId'),
          _BlockFieldSpec('targetLocale', 'لغة الصوت (مثال: tr أو ar)'),
        ];
      case 'audio_text':
        return const [
          _BlockFieldSpec('audioAssetId', 'معرّف الملف الصوتي audioAssetId'),
          _BlockFieldSpec('targetLocale', 'لغة الصوت'),
          _BlockFieldSpec('segments', 'مقاطع النص والتوقيت (JSON)', json: true, multiline: true),
        ];
      case 'video':
      case 'pdf':
      case 'file':
        return const [
          _BlockFieldSpec('assetId', 'معرّف الملف assetId'),
        ];
      case 'vocabulary_card':
        return const [
          _BlockFieldSpec('conceptId', 'معرّف المفهوم conceptId'),
        ];
      case 'quiz_ref':
        return const [
          _BlockFieldSpec('assessmentId', 'معرّف الاختبار assessmentId'),
        ];
      case 'code':
        return const [
          _BlockFieldSpec('language', 'لغة البرمجة'),
          _BlockFieldSpec('code', 'الكود', multiline: true),
        ];
      case 'formula':
        return const [
          _BlockFieldSpec('expression', 'التعبير أو المعادلة', multiline: true),
        ];
      case 'dialogue':
        return const [
          _BlockFieldSpec('turns', 'مداخلات الحوار (JSON)', json: true, multiline: true),
        ];
      case 'table':
        return const [
          _BlockFieldSpec('columns', 'أعمدة الجدول (JSON)', json: true, multiline: true),
          _BlockFieldSpec('rows', 'صفوف الجدول (JSON)', json: true, multiline: true),
        ];
      case 'spreadsheet_exercise':
        return const [
          _BlockFieldSpec('workbookAssetId', 'معرّف ملف Excel workbookAssetId'),
          _BlockFieldSpec('taskSteps', 'خطوات التمرين (JSON)', json: true, multiline: true),
        ];
      case 'code_exercise':
        return const [
          _BlockFieldSpec('taskSteps', 'خطوات التمرين (JSON)', json: true, multiline: true),
        ];
      case 'experiment':
        return [
          ..._localizedFields('title', 'عنوان التجربة'),
          const _BlockFieldSpec('subject', 'المادة (physics / chemistry / biology / general)'),
          ..._localizedFields('objective', 'هدف التجربة'),
          const _BlockFieldSpec(
            'materials',
            'المواد والأدوات',
            repeatableKind: 'material',
          ),
          const _BlockFieldSpec(
            'steps',
            'خطوات التجربة',
            repeatableKind: 'step',
          ),
          ..._localizedFields('safetyNotes', 'تنبيهات السلامة'),
          ..._localizedFields('expectedResult', 'النتيجة المتوقعة'),
          const _BlockFieldSpec('mediaAssetId', 'معرّف مادة التجربة mediaAssetId'),
          const _BlockFieldSpec('mediaKind', 'نوع المادة (video / audio / pdf / file)'),
          const _BlockFieldSpec(
            'simulation.kind',
            'المحاكاة العلمية',
            options: {
              '': 'بدون محاكاة',
              'ohms_law': 'مختبر قانون أوم',
              'hookes_law': 'مختبر قانون هوك',
              'ph_scale': 'مختبر مقياس pH',
              'simple_pendulum': 'مختبر البندول البسيط',
            },
          ),
        ];
      case 'interactive_activity':
        return const [
          _BlockFieldSpec('activityKind', 'نوع النشاط'),
          _BlockFieldSpec('configuration', 'إعدادات النشاط (JSON)', json: true, multiline: true),
        ];
      default:
        return const [
          _BlockFieldSpec('', 'بيانات الكتلة بصيغة JSON', json: true, multiline: true),
        ];
    }
  }

  Object? _readPath(Map<String, dynamic> source, String path) {
    if (path.isEmpty) return source;
    Object? value = source;
    for (final part in path.split('.')) {
      if (value is! Map) return null;
      if (value.containsKey(part)) {
        value = value[part];
      } else {
        final matchingKey = value.keys.cast<Object?>().firstWhere(
              (key) => key.toString().toLowerCase() == part.toLowerCase(),
              orElse: () => null,
            );
        value = matchingKey == null ? null : value[matchingKey];
      }
    }
    return value;
  }

  void _writePath(Map<String, dynamic> target, String path, Object? value) {
    final parts = path.split('.');
    Map<String, dynamic> current = target;
    for (var i = 0; i < parts.length - 1; i++) {
      final part = parts[i];
      final existingKey = current.keys.firstWhere(
        (key) => key.toLowerCase() == part.toLowerCase(),
        orElse: () => part,
      );
      final existing = current[existingKey];
      final child = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      current[existingKey] = child;
      current = child;
    }
    final finalPart = parts.last;
    final existingFinalKey = current.keys.firstWhere(
      (key) => key.toLowerCase() == finalPart.toLowerCase(),
      orElse: () => finalPart,
    );
    current[existingFinalKey] = value;
  }

  void _removePath(Map<String, dynamic> target, String path) {
    final parts = path.split('.');
    Map<String, dynamic> current = target;
    final parents = <Map<String, dynamic>>[];
    final parentKeys = <String>[];

    for (var i = 0; i < parts.length - 1; i++) {
      final part = parts[i];
      final existingKey = current.keys.firstWhere(
        (key) => key.toLowerCase() == part.toLowerCase(),
        orElse: () => '',
      );
      final child = existingKey.isEmpty ? null : current[existingKey];
      if (child is! Map) return;
      parents.add(current);
      parentKeys.add(existingKey);
      current = Map<String, dynamic>.from(child);
      parents.last[parentKeys.last] = current;
    }

    final finalPart = parts.last;
    final existingFinalKey = current.keys.firstWhere(
      (key) => key.toLowerCase() == finalPart.toLowerCase(),
      orElse: () => '',
    );
    if (existingFinalKey.isEmpty) return;
    current.remove(existingFinalKey);

    for (var i = parents.length - 1; i >= 0; i--) {
      final child = parents[i][parentKeys[i]];
      if (child is Map && child.isEmpty) {
        parents[i].remove(parentKeys[i]);
      } else {
        break;
      }
    }
  }

  List<String> _repeatableLocales() {
    final uniqueLocales = <String, String>{};
    for (final rawLocale in locales) {
      final locale = rawLocale.trim();
      if (locale.isNotEmpty) {
        uniqueLocales.putIfAbsent(locale.toLowerCase(), () => locale);
      }
    }
    return uniqueLocales.isEmpty
        ? const ['ar']
        : uniqueLocales.values.toList(growable: false);
  }

  String _localizedItemValue(
    Map<String, dynamic> item,
    String key, {
    required String locale,
    required String primaryLocale,
  }) {
    final value = item[key];
    if (value is String) {
      return locale.toLowerCase() == primaryLocale.toLowerCase() ? value : '';
    }
    if (value is Map) {
      for (final entry in value.entries) {
        if (entry.key.toString().trim().toLowerCase() ==
            locale.trim().toLowerCase()) {
          return entry.value is String ? entry.value as String : '';
        }
      }
    }
    return '';
  }

  void _writeLocalizedItemValue(
    Map<String, dynamic> item,
    String key,
    String locale,
    String primaryLocale,
    String value,
  ) {
    final existing = item[key];
    if (existing is String) {
      // Preserve the legacy single-language value under the course's
      // primary locale before adding the new translation.
      item[key] = <String, dynamic>{primaryLocale: existing};
    } else if (existing is! Map) {
      item[key] = <String, dynamic>{};
    }
    final localizedValues = item[key] as Map;
    final existingLocaleKey = localizedValues.keys.cast<dynamic>().firstWhere(
          (candidate) =>
              candidate.toString().trim().toLowerCase() ==
              locale.trim().toLowerCase(),
          orElse: () => locale,
        );
    localizedValues[existingLocaleKey] = value;
  }

  String _nextRepeatableId(
    List<Map<String, dynamic>> items,
    String prefix,
  ) {
    var candidate = items.length + 1;
    var id = '$prefix-$candidate';
    while (items.any((item) => item['id']?.toString() == id)) {
      candidate++;
      id = '$prefix-$candidate';
    }
    return id;
  }

  Widget _repeatableEditor(
    _BlockFieldSpec spec,
    List<Map<String, dynamic>> items,
    StateSetter setDialogState,
  ) {
    final isMaterial = spec.repeatableKind == 'material';
    final kind = isMaterial ? 'material' : 'step';
    final primaryKey = isMaterial ? 'name' : 'instruction';
    final primaryLabel = isMaterial ? 'اسم المادة أو الأداة' : 'تعليمات الخطوة';
    final prefix = isMaterial ? 'material' : 'step';
    final itemLocales = _repeatableLocales();

    String fieldKey(String field, Object? id, String locale) {
      final base = 'lesson-block-repeatable-$kind-$field-$id';
      return locale.toLowerCase() == itemLocales.first.toLowerCase()
          ? base
          : '$base-$locale';
    }

    return Column(
      key: ValueKey('lesson-block-repeatable-$kind'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                spec.label,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            OutlinedButton.icon(
              key: ValueKey('lesson-block-repeatable-add-$kind'),
              onPressed: () {
                setDialogState(() {
                  final id = _nextRepeatableId(items, prefix);
                  if (isMaterial) {
                    items.add({
                      'id': id,
                      'name': <String, dynamic>{
                        for (final locale in itemLocales) locale: '',
                      },
                      'quantity': <String, dynamic>{
                        for (final locale in itemLocales) locale: '',
                      },
                      'notes': <String, dynamic>{
                        for (final locale in itemLocales) locale: '',
                      },
                    });
                  } else {
                    items.add({
                      'id': id,
                      'instruction': <String, dynamic>{
                        for (final locale in itemLocales) locale: '',
                      },
                      'hint': <String, dynamic>{
                        for (final locale in itemLocales) locale: '',
                      },
                      'order': items.length,
                    });
                  }
                });
              },
              icon: const Icon(Icons.add),
              label: Text(isMaterial ? 'إضافة مادة' : 'إضافة خطوة'),
            ),
          ],
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              isMaterial
                  ? 'لم تتم إضافة مواد أو أدوات بعد.'
                  : 'لم تتم إضافة خطوات بعد.',
              style: const TextStyle(color: Colors.grey),
            ),
          ),
        for (var index = 0; index < items.length; index++)
          Card(
            key: ValueKey(
              'lesson-block-repeatable-$kind-${items[index]['id'] ?? index}',
            ),
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isMaterial ? 'المادة ${index + 1}' : 'الخطوة ${index + 1}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      IconButton(
                        key: ValueKey(
                          'lesson-block-repeatable-up-$kind-${items[index]['id']}',
                        ),
                        tooltip: 'نقل إلى الأعلى',
                        onPressed: index == 0
                            ? null
                            : () {
                                setDialogState(() {
                                  final item = items.removeAt(index);
                                  items.insert(index - 1, item);
                                  if (!isMaterial) {
                                    for (var i = 0; i < items.length; i++) {
                                      items[i]['order'] = i;
                                    }
                                  }
                                });
                              },
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        key: ValueKey(
                          'lesson-block-repeatable-down-$kind-${items[index]['id']}',
                        ),
                        tooltip: 'نقل إلى الأسفل',
                        onPressed: index == items.length - 1
                            ? null
                            : () {
                                setDialogState(() {
                                  final item = items.removeAt(index);
                                  items.insert(index + 1, item);
                                  if (!isMaterial) {
                                    for (var i = 0; i < items.length; i++) {
                                      items[i]['order'] = i;
                                    }
                                  }
                                });
                              },
                        icon: const Icon(Icons.arrow_downward),
                      ),
                      IconButton(
                        key: ValueKey(
                          'lesson-block-repeatable-remove-$kind-${items[index]['id']}',
                        ),
                        tooltip: 'حذف',
                        onPressed: () {
                          setDialogState(() {
                            items.removeAt(index);
                            if (!isMaterial) {
                              for (var i = 0; i < items.length; i++) {
                                items[i]['order'] = i;
                              }
                            }
                          });
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                  for (final locale in itemLocales) ...[
                    TextFormField(
                      key: ValueKey(
                        fieldKey(primaryKey, items[index]['id'], locale),
                      ),
                      initialValue: _localizedItemValue(
                        items[index],
                        primaryKey,
                        locale: locale,
                        primaryLocale: itemLocales.first,
                      ),
                      decoration: InputDecoration(
                        labelText: _localeLabel(locale, primaryLabel),
                        border: const OutlineInputBorder(),
                      ),
                      maxLines: isMaterial ? 1 : 3,
                      onChanged: (value) => _writeLocalizedItemValue(
                        items[index],
                        primaryKey,
                        locale,
                        itemLocales.first,
                        value,
                      ),
                    ),
                    if (locale != itemLocales.last)
                      const SizedBox(height: 8),
                  ],
                  if (isMaterial) ...[
                    const SizedBox(height: 8),
                    for (final locale in itemLocales) ...[
                      TextFormField(
                        key: ValueKey(
                          fieldKey('quantity', items[index]['id'], locale),
                        ),
                        initialValue: _localizedItemValue(
                          items[index],
                          'quantity',
                          locale: locale,
                          primaryLocale: itemLocales.first,
                        ),
                        decoration: InputDecoration(
                          labelText: _localeLabel(locale, 'الكمية (اختياري)'),
                          border: const OutlineInputBorder(),
                        ),
                        onChanged: (value) => _writeLocalizedItemValue(
                          items[index],
                          'quantity',
                          locale,
                          itemLocales.first,
                          value,
                        ),
                      ),
                      if (locale != itemLocales.last)
                        const SizedBox(height: 8),
                    ],
                    const SizedBox(height: 8),
                    for (final locale in itemLocales) ...[
                      TextFormField(
                        key: ValueKey(
                          fieldKey('notes', items[index]['id'], locale),
                        ),
                        initialValue: _localizedItemValue(
                          items[index],
                          'notes',
                          locale: locale,
                          primaryLocale: itemLocales.first,
                        ),
                        decoration: InputDecoration(
                          labelText: _localeLabel(locale, 'ملاحظات (اختياري)'),
                          border: const OutlineInputBorder(),
                        ),
                        maxLines: 2,
                        onChanged: (value) => _writeLocalizedItemValue(
                          items[index],
                          'notes',
                          locale,
                          itemLocales.first,
                          value,
                        ),
                      ),
                      if (locale != itemLocales.last)
                        const SizedBox(height: 8),
                    ],
                  ] else ...[
                    const SizedBox(height: 8),
                    for (final locale in itemLocales) ...[
                      TextFormField(
                        key: ValueKey(
                          fieldKey('hint', items[index]['id'], locale),
                        ),
                        initialValue: _localizedItemValue(
                          items[index],
                          'hint',
                          locale: locale,
                          primaryLocale: itemLocales.first,
                        ),
                        decoration: InputDecoration(
                          labelText: _localeLabel(
                            locale,
                            'تلميح إضافي (اختياري)',
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        maxLines: 2,
                        onChanged: (value) => _writeLocalizedItemValue(
                          items[index],
                          'hint',
                          locale,
                          itemLocales.first,
                          value,
                        ),
                      ),
                      if (locale != itemLocales.last)
                        const SizedBox(height: 8),
                    ],
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<Map<String, dynamic>?> _editBlock(
    BuildContext context,
    Map<String, dynamic> original,
  ) async {
    final specs = _fieldsFor(original);
    final controllers = <String, TextEditingController>{};
    final repeatableValues = <String, List<Map<String, dynamic>>>{};
    final repeatableLocales = _repeatableLocales();
    for (final spec in specs) {
      final existing = _readPath(original, spec.path);
      if (spec.repeatableKind != null) {
        repeatableValues[spec.path] = existing is List
            ? existing
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList()
            : <Map<String, dynamic>>[];
        continue;
      }
      final initial = spec.json
          ? const JsonEncoder.withIndent('  ').convert(
              existing ?? (spec.path.isEmpty ? original : <dynamic>[]),
            )
          : existing?.toString() ?? '';
      controllers[spec.path] = TextEditingController(text: initial);
    }

    String? dialogError;
    try {
      return await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('تحرير ' + _blockTitle(original)),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final spec in specs) ...[
                      if (spec.repeatableKind != null)
                        _repeatableEditor(
                          spec,
                          repeatableValues[spec.path]!,
                          setDialogState,
                        )
                      else if (spec.options != null)
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                            'lesson-block-field-' +
                                (spec.path.isEmpty ? 'raw' : spec.path),
                          ),
                          value: spec.options!.containsKey(
                            controllers[spec.path]!.text,
                          )
                              ? controllers[spec.path]!.text
                              : '',
                          decoration: InputDecoration(
                            labelText: spec.label,
                            border: const OutlineInputBorder(),
                          ),
                          items: spec.options!.entries
                              .map((entry) => DropdownMenuItem<String>(
                                    value: entry.key,
                                    child: Text(entry.value),
                                  ))
                              .toList(growable: false),
                          onChanged: (value) {
                            setDialogState(() {
                              controllers[spec.path]!.text = value ?? '';
                            });
                          },
                        )
                      else
                        TextField(
                          key: ValueKey('lesson-block-field-' + (spec.path.isEmpty ? 'raw' : spec.path)),
                          controller: controllers[spec.path],
                          minLines: spec.multiline ? 3 : 1,
                          maxLines: spec.multiline ? 9 : 2,
                          decoration: InputDecoration(
                            labelText: spec.label,
                            alignLabelWithHint: spec.multiline,
                            border: const OutlineInputBorder(),
                            helperText: spec.json ? 'أدخل قيمة JSON صالحة.' : null,
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                    if (dialogError != null)
                      Text(
                        dialogError!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                onPressed: () {
                  try {
                    final updated = Map<String, dynamic>.from(
                      jsonDecode(jsonEncode(original)) as Map,
                    );
                    for (final spec in specs) {
                      if (spec.repeatableKind != null) {
                        final items = repeatableValues[spec.path]!;
                        final isMaterial = spec.repeatableKind == 'material';
                        for (var index = 0; index < items.length; index++) {
                          final item = items[index];
                          final id = item['id']?.toString().trim() ?? '';
                          final requiredValue = repeatableLocales
                              .map(
                                (locale) => _localizedItemValue(
                                  item,
                                  isMaterial ? 'name' : 'instruction',
                                  locale: locale,
                                  primaryLocale: repeatableLocales.first,
                                ),
                              )
                              .firstWhere(
                                (value) => value.trim().isNotEmpty,
                                orElse: () => '',
                              )
                              .trim();
                          if (id.isEmpty || requiredValue.isEmpty) {
                            throw FormatException(
                              isMaterial
                                  ? 'أدخل اسم المادة في كل عنصر قبل الحفظ.'
                                  : 'أدخل تعليمات كل خطوة قبل الحفظ.',
                            );
                          }
                          if (!isMaterial) item['order'] = index;
                        }
                        _writePath(updated, spec.path, items);
                        continue;
                      }
                      final raw = controllers[spec.path]!.text;
                      if (spec.options != null) {
                        if (raw.isEmpty) {
                          _removePath(updated, spec.path);
                        } else {
                          _writePath(updated, spec.path, raw);
                        }
                      } else if (spec.json) {
                        final decoded = jsonDecode(raw);
                        if (spec.path.isEmpty) {
                          if (decoded is! Map) {
                            throw const FormatException('يجب أن تكون بيانات الكتلة كائناً JSON.');
                          }
                          Navigator.pop(
                            dialogContext,
                            Map<String, dynamic>.from(decoded),
                          );
                          return;
                        }
                        _writePath(updated, spec.path, decoded);
                      } else {
                        _writePath(updated, spec.path, raw);
                      }
                    }
                    Navigator.pop(dialogContext, updated);
                  } catch (error) {
                    setDialogState(() {
                      dialogError = 'تحقق من البيانات: ' + error.toString();
                    });
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ التعديل'),
              ),
            ],
          ),
        ),
      );
    } finally {
      await WidgetsBinding.instance.endOfFrame;
      for (final controller in controllers.values) {
        controller.dispose();
      }
    }
  }

  Future<String?> _editRaw(BuildContext context) async {
    final controller = TextEditingController(text: value);
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('تحرير متقدم لمحتوى الدرس'),
          content: SizedBox(
            width: 650,
            child: TextField(
              controller: controller,
              minLines: 8,
              maxLines: 18,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                helperText: 'يجب أن تكون القيمة مصفوفة JSON تحتوي على كتل الدرس.',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  final decoded = jsonDecode(controller.text);
                  if (decoded is! List || decoded.any((item) => item is! Map)) {
                    throw const FormatException('المطلوب مصفوفة من كتل JSON.');
                  }
                  Navigator.pop(dialogContext, controller.text);
                } catch (error) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('صيغة JSON غير صحيحة: ' + error.toString())),
                  );
                }
              },
              child: const Text('تطبيق JSON'),
            ),
          ],
        ),
      );
    } finally {
      await WidgetsBinding.instance.endOfFrame;
      controller.dispose();
    }
  }

  void _publish(List<Map<String, dynamic>> blocks) {
    onChanged(const JsonEncoder.withIndent('  ').convert(blocks));
  }

  @override
  Widget build(BuildContext context) {
    final blocks = _decodeBlocks();
    if (blocks == null) {
      return Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('تعذر قراءة كتل الدرس. صحّح صيغة JSON قبل متابعة التحرير.'),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final updated = await _editRaw(context);
                  if (updated != null) onChanged(updated);
                },
                icon: const Icon(Icons.code),
                label: const Text('إصلاح JSON'),
              ),
            ],
          ),
        ),
      );
    }

    if (blocks.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.post_add_outlined),
              const SizedBox(width: 10),
              const Expanded(child: Text('لا توجد كتل بعد. استخدم «إضافة كتلة محتوى» لبناء الدرس.')),
              Text(blocks.length.toString(), style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < blocks.length; index++)
          Card(
            key: ValueKey('lesson-block-card-' + index.toString()),
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 10, end: 6, top: 4, bottom: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    child: Text((index + 1).toString(), style: const TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_blockTitle(blocks[index]), style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          _blockSummary(blocks[index]),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    key: ValueKey('lesson-block-action-menu-' + index.toString()),
                    tooltip: 'إجراءات الكتلة',
                    onSelected: (action) async {
                      if (action == 'edit') {
                        final updated = await _editBlock(context, blocks[index]);
                        if (updated == null) return;
                        final next = List<Map<String, dynamic>>.from(blocks);
                        next[index] = updated;
                        _publish(next);
                      } else if (action == 'up' && index > 0) {
                        final next = List<Map<String, dynamic>>.from(blocks);
                        final item = next.removeAt(index);
                        next.insert(index - 1, item);
                        _publish(next);
                      } else if (action == 'down' && index < blocks.length - 1) {
                        final next = List<Map<String, dynamic>>.from(blocks);
                        final item = next.removeAt(index);
                        next.insert(index + 1, item);
                        _publish(next);
                      } else if (action == 'delete') {
                        final next = List<Map<String, dynamic>>.from(blocks)
                          ..removeAt(index);
                        _publish(next);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.edit_outlined),
                          title: Text('تحرير الكتلة'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'up',
                        enabled: index > 0,
                        child: const ListTile(
                          dense: true,
                          leading: Icon(Icons.arrow_upward),
                          title: Text('نقل إلى الأعلى'),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'down',
                        enabled: index < blocks.length - 1,
                        child: const ListTile(
                          dense: true,
                          leading: Icon(Icons.arrow_downward),
                          title: Text('نقل إلى الأسفل'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.delete_outline),
                          title: Text('حذف الكتلة'),
                        ),
                      ),
                    ],
                    icon: const Icon(Icons.more_vert),
                  ),
                ],
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () async {
              final updated = await _editRaw(context);
              if (updated != null) onChanged(updated);
            },
            icon: const Icon(Icons.code),
            label: const Text('تحرير JSON المتقدم'),
          ),
        ),
      ],
    );
  }
}

class _BlockFieldSpec {
  const _BlockFieldSpec(
    this.path,
    this.label, {
    this.json = false,
    this.multiline = false,
    this.options,
    this.repeatableKind,
  });

  final String path;
  final String label;
  final bool json;
  final bool multiline;
  final Map<String, String>? options;
  final String? repeatableKind;
}
