# تدقيق استيراد أكاديمية البرمجة — 2026-12-04

## النتيجة

- المصدر: `ibrahemsy/flutter-programming-academy`
- الفرع: `main`
- Commit المصدر: `bbcbf66c8871420d384e7faa986c585e6edeaaa9`
- الملفات التعليمية المنقولة: **24 ملف دورة** + فهرس المصدر.
- المستويات المسجلة: **120** (خمسة مستويات في كل ملف).
- الدروس المسجلة: **211**.
- اختبارات الدروس: **211**.
- الاختبارات المرحلية/النهائية: **96**.
- الأسئلة المسجلة في اختبارات الدروس والاختبارات المرحلية: **319**.
- الدروس ذات المحتوى المفقود أو القصير جداً وفق فحص أولي (أقل من 15 حرفاً): **16**.

هذه الأرقام إحصاء بنيوي للملفات وليست اعتماداً لجودة المناهج. وجود 5 مستويات لا يعني أن كل مستوى يحتوي تسلسلاً تعليمياً كافياً أو أن الأسئلة شاملة.

## فجوة الفهرس

فهرس المصدر `assets/courses/index.json` يعلن **64** اسماً، بينما الشجرة الفعلية تحتوي **24** ملف دورة فقط. الملفات الـ41 التالية مدرجة في الفهرس لكنها غير موجودة في الشجرة عند الفحص:

- `bash.json`
- `c_lang.json`
- `c_libs.json`
- `computer_basics.json`
- `cpp_libs.json`
- `dart_libs.json`
- `data_entry.json`
- `digital_literacy.json`
- `django.json`
- `email_professional.json`
- `go_libs.json`
- `html_css.json`
- `internet_skills.json`
- `java_libs.json`
- `js_libs.json`
- `kotlin_libs.json`
- `nodejs.json`
- `office_excel.json`
- `office_powerpoint.json`
- `office_word.json`
- `pc_maintenance.json`
- `php_libs.json`
- `r_lang.json`
- `r_libs.json`
- `react.json`
- `react_native.json`
- `ruby.json`
- `ruby_libs.json`
- `rust.json`
- `rust_libs.json`
- `scala.json`
- `scala_libs.json`
- `solidity.json`
- `solidity_libs.json`
- `spring.json`
- `swift.json`
- `swift_libs.json`
- `typescript_libs.json`
- `typing_skills.json`
- `vue.json`

لا يجوز عرض هذه الملفات كدورات جاهزة؛ يجب إنشاؤها بمحتوى تعليمي حقيقي أو إزالتها من الفهرس لاحقاً بعد موافقة تحريرية.

## فحوص الجودة المطلوبة قبل النشر

1. مراجعة علمية وتقنية لكل درس ومثال برمجي.
2. تدقيق مفاتيح الإجابات `correctIndex` وصحة الشروح والخيارات.
3. كشف التكرار بين الدورات، خصوصاً بين دورات اللغة الأساسية ومكتباتها.
4. قياس عمق الدرس: أهداف تعلم، شرح كافٍ، أمثلة، تطبيق عملي، ملخص، ومصادر.
5. إضافة مراجع وتواريخ مراجعة للمعلومات التقنية المتغيرة.
6. اختبار تدرج المتطلبات السابقة وربط الاختبارات بالمستويات الصحيحة.
7. توحيد معرّفات الدروس والأسئلة مع إضافة مصدر كل عنصر.
8. مراجعة حقوق أي نصوص أو أمثلة أو صور من أطراف ثالثة قبل النشر العام.

## حقوق المحتوى

لم يظهر ملف `LICENSE` أو `COPYING` في شجرة المصدر التي فُحصت. تم نقل هذه الملفات إلى المستودع المركزي بناءً على طلب مالك المستودع بجمع مشاريعه، مع الاحتفاظ بالمصدر والـcommit. يجب التحقق من أي محتوى لطرف ثالث قبل إعادة التوزيع العام.

## مسارات النقل

- الملفات الأصلية المنقولة: `content/imports/flutter-programming-academy/assets/courses/`
- بيانات المصدر: `content/imports/flutter-programming-academy/SOURCE_MANIFEST.json` وملفات الدفعات داخل `batches/`
- فهرس المنصة الموحد الأولي: `content/catalog/courses.json`
