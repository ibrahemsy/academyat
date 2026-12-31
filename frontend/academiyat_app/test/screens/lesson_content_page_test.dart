import 'package:academiyat_app/screens/catalogue/lesson_content_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders a structured science experiment for learners',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-experiment',
          'title': {'ar': 'تجربة التبخر'},
          'content': {
            'blocks': [
              {
                'id': 'experiment-one',
                'type': 'experiment',
                'title': {
                  'ar': 'تجربة التبخر',
                  'en': 'Evaporation experiment',
                },
                'subject': 'physics',
                'objective': {'ar': 'ملاحظة تحول الماء إلى بخار'},
                'materials': [
                  {'id': 'glass', 'name': {'ar': 'كأس زجاجي'}},
                  {'id': 'water', 'name': {'ar': 'ماء'}},
                ],
                'steps': [
                  {
                    'id': 'step-1',
                    'instruction': {'ar': 'ضع الماء في الكأس'},
                  },
                  {
                    'id': 'step-2',
                    'instruction': {'ar': 'راقب التبخر'},
                  },
                ],
                'safetyNotes': {'ar': 'ابتعد عن مصدر الحرارة'},
                'expectedResult': {'ar': 'يتحول جزء من الماء إلى بخار'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('تجربة التبخر'), findsWidgets);
    expect(find.text('الفيزياء'), findsOneWidget);
    expect(find.text('هدف التجربة'), findsOneWidget);
    expect(find.text('ملاحظة تحول الماء إلى بخار'), findsOneWidget);
    expect(find.text('المواد والأدوات'), findsOneWidget);
    expect(find.text('كأس زجاجي'), findsOneWidget);
    expect(find.text('خطوات التنفيذ'), findsOneWidget);
    expect(find.text('ضع الماء في الكأس'), findsOneWidget);
    expect(find.text('النتيجة المتوقعة'), findsOneWidget);
    expect(find.text('يتحول جزء من الماء إلى بخار'), findsOneWidget);
    expect(find.text('السلامة'), findsOneWidget);
    expect(find.text('ابتعد عن مصدر الحرارة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('runs the interactive Ohms law experiment simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-ohms-law',
          'title': {'ar': 'قانون أوم'},
          'content': {
            'blocks': [
              {
                'id': 'ohms-law-experiment',
                'type': 'experiment',
                'title': {'ar': 'دراسة قانون أوم'},
                'subject': 'physics',
                'objective': {'ar': 'اكتشاف العلاقة بين الجهد والمقاومة والتيار'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'ohms_law'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر قانون أوم'), findsOneWidget);
    expect(find.text('شدة التيار: 0.060 أمبير'), findsOneWidget);
    expect(find.textContaining('محاكاة حسابية تعليمية فقط'), findsOneWidget);

    final voltageSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('ohms-law-voltage-slider')),
    );
    voltageSlider.onChanged!(12);
    await tester.pump();
    expect(find.text('شدة التيار: 0.120 أمبير'), findsOneWidget);

    final resistanceSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('ohms-law-resistance-slider')),
    );
    resistanceSlider.onChanged!(200);
    await tester.pump();
    expect(find.text('شدة التيار: 0.060 أمبير'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('runs the interactive Hooke law spring simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-hookes-law',
          'title': {'ar': 'قانون هوك'},
          'content': {
            'blocks': [
              {
                'id': 'hookes-law-experiment',
                'type': 'experiment',
                'title': {'ar': 'مرونة النابض'},
                'subject': 'physics',
                'objective': {'ar': 'استكشاف العلاقة بين القوة والاستطالة'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'hookes_law'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر قانون هوك للمرونة'), findsOneWidget);
    expect(find.text('قوة النابض: 5.00 نيوتن'), findsOneWidget);
    expect(find.text('طاقة الوضع المرونية: 0.250 جول'), findsOneWidget);

    final extensionSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('hookes-law-extension-slider')),
    );
    extensionSlider.onChanged!(0.20);
    await tester.pump();

    expect(find.text('قوة النابض: 10.00 نيوتن'), findsOneWidget);
    expect(find.text('طاقة الوضع المرونية: 1.000 جول'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('runs the interactive pH scale chemistry simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-ph-scale',
          'title': {'ar': 'مقياس الأس الهيدروجيني'},
          'content': {
            'blocks': [
              {
                'id': 'ph-scale-experiment',
                'type': 'experiment',
                'title': {'ar': 'تمييز الأحماض والقواعد'},
                'subject': 'chemistry',
                'objective': {'ar': 'استكشاف أثر قيمة pH على طبيعة المحلول'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'ph_scale'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر مقياس الأس الهيدروجيني pH'), findsOneWidget);
    expect(find.text('محلول متعادل'), findsOneWidget);
    expect(find.text('قيمة pOH: 7.0'), findsOneWidget);
    expect(
      find.textContaining('1.0e-7 مول/لتر'),
      findsNWidgets(2),
    );

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('ph-scale-slider')),
    );
    slider.onChanged!(3.0);
    await tester.pump();

    expect(find.text('محلول حمضي'), findsOneWidget);
    expect(find.text('قيمة pOH: 11.0'), findsOneWidget);
    expect(find.textContaining('1.0e-3 مول/لتر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('runs the interactive simple pendulum physics simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-simple-pendulum',
          'title': {'ar': 'البندول البسيط'},
          'content': {
            'blocks': [
              {
                'id': 'simple-pendulum-experiment',
                'type': 'experiment',
                'title': {'ar': 'قياس الزمن الدوري'},
                'subject': 'physics',
                'objective': {'ar': 'دراسة أثر طول الخيط والجاذبية'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'simple_pendulum'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر البندول البسيط'), findsOneWidget);
    expect(find.text('زمن الدورة: 2.01 ثانية'), findsOneWidget);
    expect(find.text('التردد: 0.50 هرتز'), findsOneWidget);

    final lengthSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('simple-pendulum-length-slider')),
    );
    lengthSlider.onChanged!(2.0);
    await tester.pump();

    expect(find.text('زمن الدورة: 2.84 ثانية'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('runs the interactive density and buoyancy simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-density-lab',
          'title': {'ar': 'درس الكثافة والطفو'},
          'content': {
            'blocks': [
              {
                'id': 'density-lab-experiment',
                'type': 'experiment',
                'title': {'ar': 'الكثافة والطفو'},
                'subject': 'physics',
                'objective': {'ar': 'استكشاف أثر الكتلة والحجم على الطفو'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'density_lab'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر الكثافة والطفو'), findsOneWidget);
    expect(find.text('الكثافة: 1.00 غ/سم³'), findsOneWidget);
    expect(find.text('كثافة الجسم قريبة من كثافة الماء'), findsOneWidget);

    final massSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('density-lab-mass-slider')),
    );
    massSlider.onChanged!(300);
    await tester.pump();

    expect(find.text('الكثافة: 3.00 غ/سم³'), findsOneWidget);
    expect(find.text('الجسم يغوص في الماء'), findsOneWidget);

    final volumeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('density-lab-volume-slider')),
    );
    volumeSlider.onChanged!(400);
    await tester.pump();

    expect(find.text('الكثافة: 0.75 غ/سم³'), findsOneWidget);
    expect(find.text('الجسم يطفو على الماء'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('runs the interactive Boyle law gas simulation',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-boyles-law',
          'title': {'ar': 'قانون بويل'},
          'content': {
            'blocks': [
              {
                'id': 'boyles-law-experiment',
                'type': 'experiment',
                'title': {'ar': 'قانون بويل'},
                'subject': 'physics',
                'objective': {'ar': 'دراسة علاقة الضغط بالحجم'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'boyles_law'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر قانون بويل'), findsOneWidget);
    expect(find.text('الضغط: 100.0 كيلوباسكال'), findsOneWidget);

    final volumeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('boyles-law-volume-slider')),
    );
    volumeSlider.onChanged!(0.5);
    await tester.pump();

    expect(find.text('الضغط: 200.0 كيلوباسكال'), findsOneWidget);

    volumeSlider.onChanged!(2.0);
    await tester.pump();

    expect(find.text('الضغط: 50.0 كيلوباسكال'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('updates wavelength from frequency and wave speed',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-wave-motion',
          'title': {'ar': 'انتشار الموجات'},
          'content': {
            'blocks': [
              {
                'id': 'wave-motion-experiment',
                'type': 'experiment',
                'title': {'ar': 'الموجات الميكانيكية'},
                'subject': 'physics',
                'objective': {'ar': 'استكشاف العلاقة بين السرعة والتردد والطول الموجي'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'wave_motion'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر الموجات'), findsOneWidget);
    expect(find.text('الطول الموجي: 3.00 متر'), findsOneWidget);

    final frequencySlider = tester.widget<Slider>(
      find.byKey(const ValueKey('wave-motion-frequency-slider')),
    );
    frequencySlider.onChanged!(6.0);
    await tester.pump();

    expect(find.text('الطول الموجي: 2.00 متر'), findsOneWidget);
    expect(find.text('سرعة انتشار الموجة: 12.0 م/ث'), findsOneWidget);

    final speedSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('wave-motion-speed-slider')),
    );
    speedSlider.onChanged!(18.0);
    await tester.pump();

    expect(find.text('الطول الموجي: 3.00 متر'), findsOneWidget);
    expect(find.text('سرعة انتشار الموجة: 18.0 م/ث'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calculates equivalent resistance and current for series and parallel circuits',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-series-parallel-circuit',
          'title': {'ar': 'الدوائر الكهربائية'},
          'content': {
            'blocks': [
              {
                'id': 'series-parallel-experiment',
                'type': 'experiment',
                'title': {'ar': 'مختبر المقاومات'},
                'subject': 'physics',
                'objective': {'ar': 'مقارنة التوصيل على التوالي والتوازي'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'series_parallel_circuit'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر الدوائر الكهربائية'), findsOneWidget);
    expect(find.text('المقاومة المكافئة: 30.00 أوم'), findsOneWidget);
    expect(find.text('التيار الكلي: 0.400 أمبير'), findsOneWidget);
    expect(
      find.text('الفرع الأول: 0.400 أمبير ، والجهد عليه 4.00 فولت'),
      findsOneWidget,
    );
    expect(
      find.text('الفرع الثاني: 0.400 أمبير ، والجهد عليه 8.00 فولت'),
      findsOneWidget,
    );

    await tester.tap(find.text('توازي'));
    await tester.pumpAndSettle();

    expect(find.text('المقاومة المكافئة: 6.67 أوم'), findsOneWidget);
    expect(find.text('التيار الكلي: 1.800 أمبير'), findsOneWidget);
    expect(
      find.text('الفرع الأول: 1.200 أمبير ، والجهد عليه 12.00 فولت'),
      findsOneWidget,
    );
    expect(
      find.text('الفرع الثاني: 0.600 أمبير ، والجهد عليه 12.00 فولت'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('series-parallel-circuit-diagram')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });


  testWidgets('calculates acceleration, final velocity and displacement for Newton second law',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-newtons-second-law',
          'title': {'ar': 'قوانين نيوتن'},
          'content': {
            'blocks': [
              {
                'id': 'newtons-second-law-experiment',
                'type': 'experiment',
                'title': {'ar': 'قانون نيوتن الثاني'},
                'subject': 'physics',
                'objective': {'ar': 'دراسة العلاقة بين القوة والكتلة والتسارع'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'newtons_second_law'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر قانون نيوتن الثاني'), findsOneWidget);
    expect(find.text('التسارع: 4.00 م/ث²'), findsOneWidget);
    expect(find.text('السرعة النهائية: 16.00 م/ث'), findsOneWidget);
    expect(find.text('الإزاحة: 32.00 متر'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('newtons-second-law-force-diagram')),
      findsOneWidget,
    );

    final massSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('newtons-mass-slider')),
    );
    massSlider.onChanged!(10.0);
    await tester.pump();

    expect(find.text('التسارع: 2.00 م/ث²'), findsOneWidget);
    expect(find.text('السرعة النهائية: 8.00 م/ث'), findsOneWidget);
    expect(find.text('الإزاحة: 16.00 متر'), findsOneWidget);

    final timeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('newtons-time-slider')),
    );
    timeSlider.onChanged!(8.0);
    await tester.pump();

    expect(find.text('السرعة النهائية: 16.00 م/ث'), findsOneWidget);
    expect(find.text('الإزاحة: 64.00 متر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('calculates molarity before and after dilution from editable volumes',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-molarity-dilution',
          'title': {'ar': 'المحاليل والتركيز'},
          'content': {
            'blocks': [
              {
                'id': 'molarity-dilution-experiment',
                'type': 'experiment',
                'title': {'ar': 'المولارية والتخفيف'},
                'subject': 'chemistry',
                'objective': {'ar': 'حساب التركيز قبل التخفيف وبعده'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'molarity_dilution'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر المولارية والتخفيف'), findsOneWidget);
    expect(find.text('التركيز قبل التخفيف: 0.50 مول/لتر'), findsOneWidget);
    expect(find.text('الحجم النهائي: 2.00 لتر'), findsOneWidget);
    expect(find.text('التركيز بعد التخفيف: 0.25 مول/لتر'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('molarity-dilution-beaker')),
      findsOneWidget,
    );

    final soluteSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('molarity-solute-slider')),
    );
    soluteSlider.onChanged!(1.0);
    await tester.pump();

    expect(find.text('التركيز قبل التخفيف: 1.00 مول/لتر'), findsOneWidget);
    expect(find.text('التركيز بعد التخفيف: 0.50 مول/لتر'), findsOneWidget);

    final initialVolumeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('molarity-initial-volume-slider')),
    );
    initialVolumeSlider.onChanged!(2.0);
    await tester.pump();

    expect(find.text('التركيز قبل التخفيف: 0.50 مول/لتر'), findsOneWidget);
    expect(find.text('الحجم النهائي: 3.00 لتر'), findsOneWidget);
    expect(find.text('التركيز بعد التخفيف: 0.33 مول/لتر'), findsOneWidget);

    final addedSolventSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('molarity-added-solvent-slider')),
    );
    addedSolventSlider.onChanged!(0.0);
    await tester.pump();

    expect(find.text('الحجم النهائي: 2.00 لتر'), findsOneWidget);
    expect(find.text('التركيز بعد التخفيف: 0.50 مول/لتر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('calculates pH before, at and after strong acid-base equivalence',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LessonContentPage(
        academyId: 'academy-one',
        courseId: 'course-one',
        levelId: 'level-one',
        lesson: {
          'id': 'lesson-acid-base-titration',
          'title': {'ar': 'المعايرة'},
          'content': {
            'blocks': [
              {
                'id': 'acid-base-titration-experiment',
                'type': 'experiment',
                'title': {'ar': 'معايرة حمض وقاعدة'},
                'subject': 'chemistry',
                'objective': {'ar': 'تحديد نقطة التكافؤ'},
                'materials': [],
                'steps': [],
                'simulation': {'kind': 'acid_base_titration'},
              },
            ],
          },
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('مختبر المعايرة الحمضية–القاعدية'), findsOneWidget);
    expect(find.text('حجم القاعدة عند التكافؤ: 50.0 مل'), findsOneWidget);
    expect(find.text('قيمة pH الحالية: 1.95'), findsOneWidget);
    expect(find.text('المحلول حمضي: الحمض في فائض'), findsOneWidget);

    final baseVolumeSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('titration-base-volume-slider')),
    );
    baseVolumeSlider.onChanged!(0.05);
    await tester.pump();

    expect(find.text('قيمة pH الحالية: 7.00'), findsOneWidget);
    expect(find.text('نقطة التكافؤ: تعادل مولات الحمض والقاعدة'), findsOneWidget);

    baseVolumeSlider.onChanged!(0.06);
    await tester.pump();

    expect(find.text('قيمة pH الحالية: 11.96'), findsOneWidget);
    expect(find.text('المحلول قاعدي: القاعدة في فائض'), findsOneWidget);

    final acidConcentrationSlider = tester.widget<Slider>(
      find.byKey(const ValueKey('titration-acid-concentration-slider')),
    );
    acidConcentrationSlider.onChanged!(0.2);
    await tester.pump();

    expect(find.text('حجم القاعدة عند التكافؤ: 100.0 مل'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


}
