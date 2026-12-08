import 'package:flutter/material.dart';
import 'student_language_profile.dart';
import 'visual_vocabulary_repository.dart';

class VisualVocabularyPage extends StatefulWidget {
  const VisualVocabularyPage({super.key,
    this.profile = StudentLanguageProfile.arabicToTurkish});
  final StudentLanguageProfile profile;
  @override
  State<VisualVocabularyPage> createState() => _VisualVocabularyPageState();
}

class _VisualVocabularyPageState extends State<VisualVocabularyPage> {
  late Future<VisualVocabularyCategory> _category;
  int _index = 0;
  bool _revealed = false;
  @override
  void initState() {
    super.initState();
    _category = const VisualVocabularyRepository().loadCategory(
      'assets/language_library/categories/fruits.json');
  }
  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    const labels = {'ar':'العربية','tr':'Türkçe','en':'English'};
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('المكتبة البصرية للغات')),
        body: FutureBuilder<VisualVocabularyCategory>(
          future: _category,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return Center(child: Text('تعذر تحميل المكتبة: ${snapshot.error}'));
            final category = snapshot.data!;
            final items = category.forProfile(profile);
            if (items.isEmpty) return const Center(child: Text('لا توجد مفردات مكتملة باللغات المحددة'));
            final item = items[_index % items.length];
            final meanings = item.meaningsFor(profile);
            return ListView(padding: const EdgeInsets.all(20), children: [
              Text(category.names[profile.nativeLanguage] ?? category.id,
                style: Theme.of(context).textTheme.headlineSmall),
              Wrap(spacing: 8, children: [for (final code in profile.visibleLanguages)
                Chip(label: Text(labels[code] ?? code))]),
              Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
                if (item.status == 'ready')
                  Image.asset('assets/language_library/${item.file}',
                    height: 180, fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 88))
                else
                  const Icon(Icons.image_search_outlined, size: 88),
                Text('كود المفردة: ${item.code}'),
                const SizedBox(height: 12),
                if (_revealed) for (final code in profile.visibleLanguages)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Expanded(child: Text(labels[code] ?? code)),
                      Text(meanings[code] ?? '', style: Theme.of(context).textTheme.titleLarge),
                    ]))
                else const Text('تأمل المفردة وحاول تذكر اسمها بالتركية'),
                FilledButton.icon(
                  onPressed: () => setState(() => _revealed = !_revealed),
                  icon: Icon(_revealed ? Icons.visibility_off : Icons.visibility),
                  label: Text(_revealed ? 'إخفاء المعاني' : 'إظهار المعاني')),
              ]))),
              Text('المفردة ${_index + 1} من ${items.length}', textAlign: TextAlign.center),
              LinearProgressIndicator(value: (_index + 1) / items.length),
              OutlinedButton.icon(
                onPressed: () => setState(() { _index = (_index + 1) % items.length; _revealed = false; }),
                icon: const Icon(Icons.arrow_back), label: const Text('المفردة التالية')),
              const Text('تعرض الصفحة لغات ملف الطالب فقط. الصور والنطق الفعليان يضافان عند تجهيز الأصول.',
                textAlign: TextAlign.center),
            ]);
          },
        ),
      ),
    );
  }
}
