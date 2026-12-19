import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _reviewBlue = Color(0xFF3978F6);
const _reviewInk = Color(0xFF17243A);

class VocabularyWord {
  const VocabularyWord(this.id, this.word, this.meaning, this.example, [this.category = 'عام']);
  final String id;
  final String word;
  final String meaning;
  final String example;
  final String category;
}

const starterVocabulary = <VocabularyWord>[
  VocabularyWord('hello', 'Hello', 'مرحباً', 'Hello, my name is Adam.', 'التحية'),
  VocabularyWord('welcome', 'Welcome', 'أهلاً وسهلاً', 'Welcome to our class.', 'التحية'),
  VocabularyWord('family', 'Family', 'عائلة', 'My family is very kind.', 'العائلة'),
  VocabularyWord('friend', 'Friend', 'صديق', 'Sara is my friend.', 'العائلة'),
  VocabularyWord('school', 'School', 'مدرسة', 'I go to school every day.', 'الدراسة'),
  VocabularyWord('teacher', 'Teacher', 'معلّم / معلّمة', 'Our teacher is helpful.', 'الدراسة'),
  VocabularyWord('water', 'Water', 'ماء', 'Can I have some water?', 'الحياة اليومية'),
  VocabularyWord('breakfast', 'Breakfast', 'وجبة الإفطار', 'I eat breakfast at seven.', 'الحياة اليومية'),
  VocabularyWord('morning', 'Morning', 'الصباح', 'Good morning, everyone.', 'الحياة اليومية'),
  VocabularyWord('beautiful', 'Beautiful', 'جميل', 'It is a beautiful day.', 'الحياة اليومية'),
  VocabularyWord('important', 'Important', 'مهم', 'Practice is important.', 'الدراسة'),
  VocabularyWord('usually', 'Usually', 'عادةً', 'I usually walk to school.', 'الحياة اليومية'),
  VocabularyWord('goodbye', 'Goodbye', 'إلى اللقاء', 'Goodbye, see you tomorrow.', 'التحية'),
  VocabularyWord('please', 'Please', 'من فضلك', 'Please open the window.', 'التحية'),
  VocabularyWord('thank_you', 'Thank you', 'شكراً لك', 'Thank you for your help.', 'التحية'),
  VocabularyWord('mother', 'Mother', 'أم', 'My mother is at home.', 'العائلة'),
  VocabularyWord('father', 'Father', 'أب', 'My father likes tea.', 'العائلة'),
  VocabularyWord('sister', 'Sister', 'أخت', 'My sister is a student.', 'العائلة'),
  VocabularyWord('book', 'Book', 'كتاب', 'This is my English book.', 'الدراسة'),
  VocabularyWord('class', 'Class', 'صف / حصة', 'Our class starts at nine.', 'الدراسة'),
  VocabularyWord('learn', 'Learn', 'يتعلّم', 'I learn English every day.', 'الدراسة'),
  VocabularyWord('food', 'Food', 'طعام', 'The food is ready.', 'الحياة اليومية'),
  VocabularyWord('home', 'Home', 'منزل', 'I go home after school.', 'الحياة اليومية'),
  VocabularyWord('today', 'Today', 'اليوم', 'Today is a good day.', 'الحياة اليومية'),
];

class VocabularyReviewScreen extends StatefulWidget {
  const VocabularyReviewScreen({super.key});

  @override
  State<VocabularyReviewScreen> createState() => _VocabularyReviewScreenState();
}

class _VocabularyReviewScreenState extends State<VocabularyReviewScreen> {
  static const _storageKey = 'spa_academy_mastered_vocabulary_v1';
  static const _reviewKey = 'spa_academy_review_again_v1';
  final Set<String> _mastered = {};
  final Set<String> _reviewAgain = {};
  int _index = 0;
  String _selectedCategory = 'الكل';
  bool _revealed = false;
  bool _loading = true;

  static const _categories = ['الكل', 'التحية', 'العائلة', 'الدراسة', 'الحياة اليومية'];

  List<VocabularyWord> get _queue {
    final words = starterVocabulary.where((word) =>
        !_mastered.contains(word.id) &&
        (_selectedCategory == 'الكل' || word.category == _selectedCategory)).toList();
    words.sort((a, b) {
      final aNeedsReview = _reviewAgain.contains(a.id) ? 0 : 1;
      final bNeedsReview = _reviewAgain.contains(b.id) ? 0 : 1;
      return aNeedsReview.compareTo(bNeedsReview);
    });
    return words;
  }

  @override
  void initState() {
    super.initState();
    _loadMastered();
  }

  Future<void> _loadMastered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _mastered.addAll(prefs.getStringList(_storageKey) ?? const []);
          _reviewAgain.addAll(prefs.getStringList(_reviewKey) ?? const []);
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markMastered() async {
    if (_queue.isEmpty) return;
    final word = _queue[_index % _queue.length];
    setState(() {
      _mastered.add(word.id);
      _reviewAgain.remove(word.id);
      _revealed = false;
      _index = 0;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_storageKey, _mastered.toList());
    await prefs.setStringList(_reviewKey, _reviewAgain.toList());
  }

  Future<void> _next() async {
    if (_queue.isEmpty) return;
    final currentQueue = _queue;
    final word = currentQueue[_index % currentQueue.length];
    final nextWord = currentQueue[( _index + 1) % currentQueue.length];
    setState(() {
      _reviewAgain.add(word.id);
      _index = _queue.indexWhere((item) => item.id == nextWord.id);
      if (_index < 0) _index = 0;
      _revealed = false;
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_reviewKey, _reviewAgain.toList());
  }

  @override
  Widget build(BuildContext context) {
    final remaining = _queue;
    final current = remaining.isEmpty ? null : remaining[_index % remaining.length];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FB),
        appBar: AppBar(
          title: const Text('مراجعة المفردات'),
          backgroundColor: Colors.white,
          foregroundColor: _reviewInk,
          elevation: 0,
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF17385F),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('خطوة صغيرة كل يوم', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Text('أتقنت ${_mastered.length} من ${starterVocabulary.length} كلمة', style: const TextStyle(color: Color(0xFFD9E9FF))),
                        const SizedBox(height: 5),
                        Text('${_reviewAgain.length} كلمة بانتظار إعادة المراجعة', style: const TextStyle(color: Color(0xFFD9E9FF), fontSize: 12)),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: _mastered.length / starterVocabulary.length,
                            minHeight: 8,
                            backgroundColor: Colors.white24,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _categories.map((category) => ChoiceChip(
                      label: Text(category),
                      selected: _selectedCategory == category,
                      onSelected: (_) => setState(() {
                        _selectedCategory = category;
                        _index = 0;
                        _revealed = false;
                      }),
                    )).toList(),
                  ),
                  const SizedBox(height: 18),
                  if (current == null)
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                      child: const Column(children: [
                        Icon(Icons.emoji_events_rounded, color: Color(0xFFE99A36), size: 48),
                        SizedBox(height: 12),
                        Text('أحسنت! راجعت كل الكلمات', style: TextStyle(color: _reviewInk, fontSize: 17, fontWeight: FontWeight.w900)),
                        SizedBox(height: 6),
                        Text('يمكنك العودة لاحقاً لمراجعتها من جديد.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF8792A5))),
                      ]),
                    )
                  else ...[
                    Text('الكلمة ${_index + 1} من ${remaining.length} المتبقية', style: const TextStyle(color: Color(0xFF8792A5), fontSize: 12)),
                    const SizedBox(height: 10),
                    Container(
                      constraints: const BoxConstraints(minHeight: 220),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(current.word, textDirection: TextDirection.ltr, style: const TextStyle(color: _reviewInk, fontSize: 32, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 18),
                          if (_revealed) ...[
                            Text(current.meaning, style: const TextStyle(color: _reviewBlue, fontSize: 22, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 12),
                            Text(current.example, textDirection: TextDirection.ltr, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF68758A), fontSize: 14)),
                          ] else
                            const Text('حاول تذكّر المعنى ثم اكشف الإجابة', style: TextStyle(color: Color(0xFF8792A5), fontSize: 13)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (!_revealed)
                      FilledButton.icon(
                        key: const ValueKey('reveal-meaning'),
                        onPressed: () => setState(() => _revealed = true),
                        icon: const Icon(Icons.visibility_rounded),
                        label: const Text('إظهار المعنى'),
                      )
                    else ...[
                      FilledButton.icon(
                        onPressed: _markMastered,
                        icon: const Icon(Icons.check_circle_rounded),
                        label: const Text('أتقنت هذه الكلمة'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const ValueKey('mark-for-review'),
                        onPressed: _next,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('أحتاج إلى مراجعتها'),
                      ),
                    ],
                  ],
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('العودة إلى الاستكشاف'),
                  ),
                ],
              ),
      ),
    );
  }
}
