// ignore_for_file: deprecated_member_use, prefer_interpolation_to_compose_strings

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _navy = Color(0xFF17385F), _blue = Color(0xFF3978F6), _ink = Color(0xFF17243A), _muted = Color(0xFF8792A5);

class Lesson {
  const Lesson(this.title, this.duration, this.intro, this.points, this.example, this.question, this.options, this.answer, this.explanation);
  final String title, duration, intro, example, question, explanation;
  final List<String> points, options;
  final int answer;
}
class LessonUnit {
  const LessonUnit(this.title, this.lessons);
  final String title;
  final List<Lesson> lessons;
}

class CourseLessonsScreen extends StatefulWidget {
  const CourseLessonsScreen({super.key, required this.courseTitle, required this.courseId});
  final String courseTitle, courseId;
  @override
  State<CourseLessonsScreen> createState() => _CourseLessonsScreenState();
}
class _CourseLessonsScreenState extends State<CourseLessonsScreen> {
  final Set<String> completed = {};
  bool _isLoading = true;

  String get _progressStorageKey => 'spa_academy_completed_${widget.courseId}';

  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getStringList(_progressStorageKey) ?? const [];
      if (mounted) setState(() => completed.addAll(saved));
    } catch (_) {
      // Keep the in-memory experience available if local storage is unavailable.
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveProgress(String lessonKey) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_progressStorageKey, completed.toList());
      final timestampKey = 'spa_academy_completed_at_${widget.courseId}_$lessonKey';
      if (!preferences.containsKey(timestampKey)) {
        await preferences.setString(timestampKey, DateTime.now().toIso8601String());
      }
    } catch (_) {
      // A storage issue must not block lesson completion in the current session.
    }
  }

  List<LessonUnit> get units => lessonCatalog[widget.courseId] ?? const [];
  int get total => units.fold(0, (n, u) => n + u.lessons.length);

  @override
  Widget build(BuildContext context) {
    final progress = total == 0 ? 0.0 : completed.length / total;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: _ink, elevation: 0, title: const Text('محتوى الدورة')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : units.isEmpty
              ? const Center(child: Text('لا توجد دروس متاحة لهذه الدورة'))
              : CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Container(
          margin: const EdgeInsets.all(16), padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(gradient: const LinearGradient(colors: [_navy, Color(0xFF2B619D)]), borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.courseTitle, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(completed.length.toString() + ' من ' + total.toString() + ' درس مكتمل', style: const TextStyle(color: Color(0xFFD9E9FF), fontSize: 12)),
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(9), child: LinearProgressIndicator(value: progress, minHeight: 8, backgroundColor: Colors.white24, color: Colors.white)),
          ]),
        )),
        for (var i = 0; i < units.length; i++) SliverToBoxAdapter(child: _unitCard(units[i], i)),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ]),
    ));
  }

  Widget _unitCard(LessonUnit unit, int unitIndex) => Container(
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 14), padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('الوحدة ' + (unitIndex + 1).toString(), style: const TextStyle(color: _blue, fontSize: 11, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(unit.title, style: const TextStyle(color: _ink, fontSize: 16, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      for (var i = 0; i < unit.lessons.length; i++) _lessonTile(unit.lessons[i], unitIndex, i),
    ]),
  );

  Widget _lessonTile(Lesson lesson, int unitIndex, int lessonIndex) {
    final key = '$unitIndex-$lessonIndex';
    final done = completed.contains(key);
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 2),
        leading: CircleAvatar(radius: 19, backgroundColor: done ? const Color(0xFFE5F8F2) : const Color(0xFFEAF1FF),
          child: Icon(done ? Icons.check_rounded : Icons.play_arrow_rounded, color: done ? const Color(0xFF22A887) : _blue)),
        title: Text(lesson.title, style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w800)),
        subtitle: Text('درس · ' + lesson.duration, style: const TextStyle(color: _muted, fontSize: 10)),
        trailing: Icon(done ? Icons.check_circle : Icons.chevron_left_rounded, color: done ? const Color(0xFF22A887) : _muted),
        onTap: () async {
          final result = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => LessonDetailScreen(lesson: lesson, number: lessonIndex + 1)));
          if (result == true && mounted) {
            setState(() => completed.add(key));
            await _saveProgress(key);
          }
        },
      ),
    );
  }
}

class LessonDetailScreen extends StatefulWidget {
  const LessonDetailScreen({super.key, required this.lesson, required this.number});
  final Lesson lesson;
  final int number;
  @override
  State<LessonDetailScreen> createState() => _LessonDetailScreenState();
}
class _LessonDetailScreenState extends State<LessonDetailScreen> {
  int? selected;
  bool submitted = false;

  @override
  Widget build(BuildContext context) {
    final lesson = widget.lesson, correct = selected == widget.lesson.answer;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: _ink, elevation: 0, title: Text('الدرس ' + widget.number.toString())),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(gradient: const LinearGradient(colors: [_navy, Color(0xFF2B619D)]), borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(lesson.duration, style: const TextStyle(color: Color(0xFFD9E9FF), fontSize: 11)),
            const SizedBox(height: 8),
            Text(lesson.title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
          ])),
        const SizedBox(height: 14),
        _contentCard('ماذا ستتعلم؟', lesson.intro),
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('النقاط الأساسية', style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            for (final point in lesson.points) Padding(padding: const EdgeInsets.only(bottom: 9), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.check_circle_rounded, color: _blue, size: 18), const SizedBox(width: 8),
              Expanded(child: Text(point, style: const TextStyle(color: _ink, fontSize: 13, height: 1.6))),
            ])),
          ])),
        const SizedBox(height: 12),
        _contentCard('مثال تطبيقي', lesson.example),
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('اختبر فهمك', style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Text(lesson.question, style: const TextStyle(color: _ink, fontSize: 13, height: 1.6, fontWeight: FontWeight.w700)),
            for (var i = 0; i < lesson.options.length; i++) Material(
              color: Colors.transparent,
              child: RadioListTile<int>(
                value: i, groupValue: selected, dense: true, contentPadding: EdgeInsets.zero, activeColor: _blue,
                onChanged: submitted ? null : (v) => setState(() => selected = v),
                title: Text(lesson.options[i], style: const TextStyle(fontSize: 12, color: _ink)),
              ),
            ),
            if (submitted) Container(width: double.infinity, padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: correct ? const Color(0xFFE5F8F2) : const Color(0xFFFFF2E4), borderRadius: BorderRadius.circular(12)),
              child: Text((correct ? 'إجابة صحيحة! ' : 'ليست الإجابة الصحيحة. ') + lesson.explanation, style: const TextStyle(fontSize: 12, height: 1.5, color: _ink))),
            if (submitted && !correct) Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () => setState(() { selected = null; submitted = false; }),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: submitted || selected == null ? null : () => setState(() => submitted = true), child: const Text('تحقق من الإجابة'))),
          ])),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: submitted && correct ? () => Navigator.pop(context, true) : null,
          icon: const Icon(Icons.task_alt_rounded), label: const Text('إكمال الدرس'))),
        const SizedBox(height: 10),
        const Text('يُحفظ تقدمك محلياً على هذا الجهاز. مزامنته بين الأجهزة تتطلب حساباً وقاعدة بيانات.',
          textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 10, height: 1.5)),
      ]),
    ));
  }

  Widget _contentCard(String title, String body) => Container(
    width: double.infinity, padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8), Text(body, style: const TextStyle(color: _ink, fontSize: 13, height: 1.7)),
    ]),
  );
}

const Map<String, List<LessonUnit>> lessonCatalog = {
  'english_a1': [
    LessonUnit('البداية والتعارف', [
      Lesson('التحية والتعريف بالنفس', '8 دقائق', 'تتعلم إلقاء التحية وذكر اسمك والسؤال عن اسم شخص آخر.', ['Hello و Hi للتحية اليومية', 'My name is… لذكر الاسم', 'What is your name? للسؤال عن الاسم'], 'Hello! My name is Lina. What is your name? — I am Omar.', 'ما العبارة المناسبة لقول «اسمي سارة»؟', ['My name is Sara.', 'How are you?', 'Good night.'], 0, 'نستخدم My name is ثم الاسم للتعريف بالنفس.'),
      Lesson('الأبجدية الإنجليزية والأصوات', '10 دقائق', 'تتعرف على الحروف الإنجليزية الكبيرة والصغيرة وبعض أصواتها.', ['تتكون الأبجدية من 26 حرفاً', 'لكل حرف اسم وقد تكون له أصوات مختلفة', 'استمع إلى الحرف ثم كرر نطقه'], 'A a — B b — C c — D d', 'كم عدد حروف الأبجدية الإنجليزية؟', ['24', '26', '28'], 1, 'تتكون الأبجدية الإنجليزية من 26 حرفاً.'),
      Lesson('الأرقام من 1 إلى 20', '9 دقائق', 'تتعلم قراءة الأرقام واستخدامها في العمر والأعداد.', ['One = 1 و Two = 2 و Three = 3', 'Eleven و Twelve لهما شكل خاص', 'How many? للسؤال عن العدد'], 'I have three books.', 'ما معنى Seven؟', ['خمسة', 'سبعة', 'تسعة'], 1, 'Seven تعني سبعة.'),
    ]),
    LessonUnit('الجمل اليومية', [
      Lesson('الضمائر وفعل be', '12 دقيقة', 'تستخدم الضمائر مع am و is و are لبناء جمل بسيطة.', ['I am', 'He is / She is', 'You are / We are / They are'], 'She is a teacher.', 'They ___ students.', ['am', 'is', 'are'], 2, 'نستخدم are مع They.'),
      Lesson('تقديم المعلومات الشخصية', '10 دقائق', 'تكوّن جملاً عن بلدك وسكنك واللغات التي تتحدثها.', ['I am from… للبلد', 'I live in… للسكن', 'I speak… للغات'], 'I am from Syria. I speak Arabic.', 'أي جملة تعني «أعيش في لندن»؟', ['I live in London.', 'I am London.', 'I speak London.'], 0, 'I live in تعني أعيش في.'),
      Lesson('أدوات السؤال الأساسية', '11 دقيقة', 'تستخدم What و Where و Who لصياغة أسئلة بسيطة.', ['What للأشياء', 'Where للمكان', 'Who للأشخاص'], 'Where are you from? — I am from Aleppo.', 'أي أداة نسأل بها عن المكان؟', ['Who', 'Where', 'What'], 1, 'Where هي أداة السؤال عن المكان.'),
    ]),
    LessonUnit('الحياة اليومية والمراجعة', [
      Lesson('أيام الأسبوع والوقت', '10 دقائق', 'تتعلم أيام الأسبوع والتعبير عن المواعيد.', ['Monday إلى Sunday', 'What day is it? للسؤال عن اليوم', 'at مع الساعة المحددة'], 'My class is on Monday at nine.', 'ما اليوم الذي يأتي بعد Tuesday؟', ['Monday', 'Wednesday', 'Friday'], 1, 'Wednesday يأتي بعد Tuesday.'),
      Lesson('مراجعة المستوى الأول', '12 دقيقة', 'تراجع التحية والتعريف بالنفس والضمائر والأسئلة الأساسية.', ['ابدأ بالتحية ثم عرّف بنفسك', 'استخدم am و is و are بشكل صحيح', 'اختر أداة السؤال المناسبة'], 'Hello, I am Noor. I live in Amman and I speak Arabic.', 'اختر الجملة الصحيحة.', ['He are happy.', 'I am ready.', 'They is here.'], 1, 'I am هي الصيغة الصحيحة مع I.'),
    ]),
    LessonUnit('الأسرة والمنزل والتسوّق', [
      Lesson('أفراد الأسرة', '9 دقائق', 'تتعلم أسماء أفراد الأسرة وكيف تصف علاقتك بهم بجمل قصيرة.', ['mother = الأم و father = الأب', 'sister = الأخت و brother = الأخ', 'my family تعني عائلتي'], 'I have one brother and two sisters.', 'ما معنى كلمة parents؟', ['الأصدقاء', 'الوالدان', 'الأطفال'], 1, 'Parents تعني الوالدين: الأم والأب.'),
      Lesson('وصف المنزل والغرف', '10 دقائق', 'تتعرف على مفردات المنزل وتصف مكان الأشياء.', ['kitchen = المطبخ و bedroom = غرفة النوم', 'living room = غرفة الجلوس', 'There is للمفرد و There are للجمع'], 'There are two bedrooms in my house.', 'أي كلمة تعني المطبخ؟', ['Kitchen', 'Garden', 'Bathroom'], 0, 'Kitchen تعني المطبخ.'),
      Lesson('الطعام والشراب', '10 دقائق', 'تستخدم أسماء أطعمة ومشروبات شائعة للتحدث عن وجباتك.', ['bread = خبز و water = ماء', 'fruit = فاكهة و vegetables = خضروات', 'I like… للتعبير عن الإعجاب'], 'I like fruit, but I do not like coffee.', 'ما معنى vegetables؟', ['الفواكه', 'الخضروات', 'المشروبات'], 1, 'Vegetables تعني الخضروات.'),
      Lesson('التسوّق والأسعار', '11 دقيقة', 'تسأل عن سعر منتج وتفهم الأرقام والتعبيرات البسيطة في المتجر.', ['How much is it? للسؤال عن السعر', 'It costs… لذكر السعر', 'cheap = رخيص و expensive = غالٍ'], 'How much is this bag? — It is ten pounds.', 'ما العبارة المناسبة للسؤال عن السعر؟', ['How old are you?', 'How much is it?', 'Where do you live?'], 1, 'How much is it? هي العبارة الشائعة للسؤال عن السعر.'),
    ]),
    LessonUnit('الروتين والوقت والطقس', [
      Lesson('الروتين اليومي', '10 دقائق', 'تصف أنشطتك المعتادة خلال اليوم باستخدام أفعال بسيطة.', ['wake up = أستيقظ و have breakfast = أتناول الفطور', 'go to work / school = أذهب إلى العمل أو المدرسة', 'usually تعني عادةً'], 'I usually wake up at seven and have breakfast.', 'ما معنى usually؟', ['نادراً', 'عادةً', 'غداً'], 1, 'Usually تعني عادةً، وتصف ما يحدث بشكل متكرر.'),
      Lesson('الساعة والمواعيد اليومية', '10 دقائق', 'تسأل عن الوقت وتذكر موعداً بسيطاً خلال يومك.', ['What time is it? للسؤال عن الوقت', 'o’clock للساعة الكاملة', 'at eight تعني عند الساعة الثامنة'], 'My English lesson starts at nine o’clock.', 'أي عبارة تعني «كم الساعة؟»', ['What time is it?', 'What is your job?', 'Where is the bus?'], 0, 'What time is it? هي صيغة السؤال عن الوقت.'),
      Lesson('الطقس والفصول', '9 دقائق', 'تصف حالة الطقس وتتعرف على كلمات شائعة للفصول.', ['sunny = مشمس و rainy = ماطر', 'cold = بارد و hot = حار', 'spring و summer و autumn و winter هي الفصول'], 'It is sunny and warm today.', 'ما معنى rainy؟', ['مشمس', 'ماطر', 'عاصف'], 1, 'Rainy تعني ماطر.'),
      Lesson('الملابس والألوان', '10 دقائق', 'تسمي قطع ملابس وألواناً وتصف ما ترتديه.', ['shirt = قميص و jacket = سترة', 'trousers = بنطال و shoes = حذاء', 'ضع اللون قبل اسم الشيء: a blue shirt'], 'I am wearing a black jacket and blue jeans.', 'أين نضع اللون في عبارة a red bag؟', ['بعد كلمة bag', 'قبل كلمة bag', 'لا نستخدم اللون'], 1, 'في الإنجليزية يأتي اللون عادةً قبل الاسم: a red bag.'),
    ]),
  ],
  'grammar_basics': [
    LessonUnit('بناء الجملة والأسماء', [
      Lesson('ترتيب الكلمات في الجملة', '9 دقائق', 'تتعرف على الترتيب الشائع: فاعل ثم فعل ثم مفعول أو تكملة.', ['ابدأ غالباً بالفاعل', 'يأتي الفعل بعد الفاعل', 'تأتي بقية المعلومات بعد الفعل'], 'Mona reads a book.', 'ما الترتيب الأساسي الصحيح؟', ['Verb + Subject + Object', 'Subject + Verb + Object', 'Object + Verb + Subject'], 1, 'الترتيب الأساسي هو الفاعل ثم الفعل ثم المفعول.'),
      Lesson('الأسماء المفردة والجمع', '10 دقائق', 'تتعلم تكوين الجمع المنتظم وبعض صيغ الجمع الشائعة.', ['نضيف s في حالات كثيرة', 'نضيف es لبعض النهايات', 'توجد جموع غير منتظمة مثل children'], 'one book → two books', 'ما جمع كلمة box؟', ['boxs', 'boxes', 'boxies'], 1, 'نضيف es إلى الكلمات المنتهية بـ x.'),
      Lesson('أدوات التنكير والتعريف a و an و the', '10 دقائق', 'تتعرف على الفرق بين a و an و the في الأسماء المفردة.', ['a قبل صوت ساكن: a book', 'an قبل صوت متحرك: an apple', 'the لشيء محدد أو معروف'], 'I have an umbrella and a bag. The bag is blue.', 'أي اختيار صحيح؟', ['a apple', 'an apple', 'the apple دائماً دون سياق'], 1, 'نستخدم an قبل apple لأنها تبدأ بصوت متحرك.')
    ]),
    LessonUnit('الأزمنة الأساسية', [
      Lesson('المضارع البسيط', '12 دقيقة', 'تستخدمه للعادات والحقائق والأمور المتكررة.', ['I work every day.', 'نضيف s غالباً مع he و she و it', 'نستخدم do و does في الأسئلة'], 'She works in a school.', 'He ___ coffee.', ['drink', 'drinks', 'drinking'], 1, 'نضيف s إلى الفعل مع He في المضارع البسيط.'),
      Lesson('المضارع المستمر', '12 دقيقة', 'تستخدمه للتعبير عن حدث يجري الآن.', ['am / is / are + verb-ing', 'نستخدم now كثيراً', 'اختر be وفق الفاعل'], 'They are studying now.', 'I ___ reading.', ['am', 'is', 'are'], 0, 'نستخدم am مع I.'),
      Lesson('الماضي البسيط', '13 دقيقة', 'تتعرف على الأحداث المنتهية في الماضي.', ['الأفعال المنتظمة غالباً تنتهي بـ ed', 'توجد أفعال غير منتظمة مثل went', 'نستخدم did في السؤال والنفي'], 'We visited our friends yesterday.', 'ما الماضي من go؟', ['goed', 'went', 'gone'], 1, 'Went هو الماضي البسيط من go.'),
      Lesson('المستقبل باستخدام will', '10 دقائق', 'تستخدم will للتحدث عن قرارات وتوقعات مستقبلية بسيطة.', ['will + الفعل بصيغته الأساسية', 'will not أو won’t للنفي', 'Will you…? للسؤال'], 'I will call you tomorrow.', 'أكمل الجملة: She will ___ tomorrow.', ['comes', 'coming', 'come'], 2, 'بعد will نستخدم الفعل بصيغته الأساسية come.')
    ]),
    LessonUnit('النفي والمراجعة', [
      Lesson('النفي وتكوين الأسئلة', '11 دقيقة', 'تستخدم not و do و does و did في الجمل الأساسية.', ['do not مع I و you و we و they', 'does not مع he و she و it', 'did not للماضي'], 'She does not work on Friday.', 'They ___ play tennis.', ['does not', 'do not', 'is not'], 1, 'نستخدم do not مع They.'),
      Lesson('اختبار مراجعة القواعد', '10 دقائق', 'تطبق القواعد في ترتيب الجملة والأزمنة والنفي.', ['راجع الفاعل والفعل', 'حدد زمن الجملة من سياقها', 'تحقق من توافق الفعل مع الفاعل'], 'Yesterday, Ali watched a film.', 'أي جملة في الماضي البسيط؟', ['Ali watches TV.', 'Ali is watching TV.', 'Ali watched TV.'], 2, 'Watched صيغة الماضي البسيط للفعل watch.'),
      Lesson('حروف الجر الأساسية للمكان', '10 دقائق', 'تستخدم in و on و under و next to لوصف مكان الأشياء.', ['in = داخل', 'on = على سطح', 'under = تحت و next to = بجانب'], 'The keys are on the table.', 'أين المفاتيح في الجملة؟', ['تحت الطاولة', 'على الطاولة', 'داخل الحقيبة'], 1, 'On the table تعني على الطاولة.')
    ]),
  ],
  'conversation': [
    LessonUnit('بدء المحادثة', [
      Lesson('بدء الحديث والتحية', '8 دقائق', 'تتعلم بدء محادثة قصيرة بطريقة مهذبة وطبيعية.', ['Hello و Good morning', 'How are you? للسؤال عن الحال', 'Nice to meet you عند التعارف'], 'A: Good morning! B: Good morning! How are you?', 'ما الرد المناسب على How are you؟', ['I am fine, thank you.', 'My name is Ali.', 'I live in Paris.'], 0, 'I am fine, thank you رد شائع ومناسب.'),
      Lesson('طرح الأسئلة ومتابعة الحديث', '10 دقائق', 'تستخدم أسئلة مفتوحة لمتابعة الحديث وإظهار الاهتمام.', ['What do you do?', 'What do you like?', 'Can you tell me more?'], 'What do you like doing at weekends?', 'أي عبارة تطلب مزيداً من التفاصيل؟', ['Goodbye.', 'Can you tell me more?', 'I am twelve.'], 1, 'Can you tell me more? تطلب تفاصيل إضافية.'),
    ]),
    LessonUnit('مواقف الحياة اليومية', [
      Lesson('في المقهى والمطعم', '10 دقائق', 'تتدرب على طلب الطعام والشراب والتعبير عن رغبتك بأدب.', ['I would like… للطلب المهذب', 'Can I have…? لطلب شيء', 'The bill, please لطلب الفاتورة'], 'I would like a cup of tea, please.', 'أي عبارة مناسبة لطلب كوب ماء؟', ['Can I have a glass of water, please?', 'Where are you from?', 'I am going home.'], 0, 'Can I have…? صيغة مهذبة للطلب.'),
      Lesson('التحدث عبر الهاتف', '9 دقائق', 'تتعلم بدء مكالمة هاتفية بسيطة وطلب التحدث إلى شخص.', ['Hello, this is… للتعريف بنفسك', 'May I speak to…? لطلب شخص', 'Please call me back لطلب معاودة الاتصال'], 'Hello, this is Adam. May I speak to Sara, please?', 'ما العبارة المناسبة لطلب التحدث إلى سارة؟', ['May I speak to Sara?', 'Where is the station?', 'I would like a sandwich.'], 0, 'May I speak to Sara? طلب مهذب للتحدث إلى سارة.'),
      Lesson('السؤال عن الاتجاهات', '11 دقيقة', 'تتعلم السؤال عن مكان والوصول إليه بتعبيرات واضحة.', ['Where is the…?', 'How can I get to…?', 'Turn left و Turn right'], 'Excuse me, how can I get to the station?', 'ما معنى Turn left؟', ['انعطف يميناً', 'انعطف يساراً', 'تابع إلى الخلف'], 1, 'Turn left تعني انعطف يساراً.'),
      Lesson('طلب المساعدة بأدب', '9 دقائق', 'تستخدم عبارات بسيطة لطلب المساعدة وفهم الاستجابة.', ['Could you help me, please?', 'Can you repeat that, please?', 'Thank you for your help'], 'Excuse me, could you help me?', 'أي عبارة تطلب إعادة الكلام؟', ['Can you repeat that, please?', 'I live near here.', 'See you tomorrow.'], 0, 'Can you repeat that, please? تطلب إعادة الكلام.'),
    ]),
    LessonUnit('التحدث بثقة', [
      Lesson('التعبير عن الرأي والتفضيل', '10 دقائق', 'تعبر عن رأيك وما تحبه أو لا تحبه بجمل قصيرة.', ['I think… للرأي', 'I prefer… للتفضيل', 'I like / I do not like للتفضيلات'], 'I prefer studying in the morning.', 'أي عبارة تعني «أفضل»؟', ['I prefer', 'I forget', 'I arrive'], 0, 'I prefer تعني أفضل.'),
      Lesson('اقتراح موعد وترتيب لقاء', '10 دقائق', 'تتعلم اقتراح وقت للقاء والرد على الدعوات البسيطة.', ['Would you like to…? للاقتراح', 'Are you free on…? للسؤال عن التفرغ', 'That sounds great! لقبول الاقتراح'], 'Would you like to meet on Saturday?', 'ما الرد الذي يقبل الاقتراح؟', ['That sounds great!', 'I am from Spain.', 'Turn right.'], 0, 'That sounds great! تعبير طبيعي عن قبول الاقتراح.'),
      Lesson('محادثة متكاملة ومراجعة', '12 دقيقة', 'تجمع التحية وطرح الأسئلة والطلب والتعبير عن الرأي في حوار.', ['ابدأ بتحية مناسبة', 'استمع ثم اطرح سؤال متابعة', 'اختم بعبارة مهذبة'], 'A: Hi! What do you do? B: I am a student. And you?', 'ما العبارة المناسبة لإنهاء محادثة بأدب؟', ['Nice talking to you. Goodbye!', 'What is your name?', 'Can I have tea?'], 0, 'Nice talking to you. Goodbye! خاتمة مهذبة.'),
    ]),
  ],
};
