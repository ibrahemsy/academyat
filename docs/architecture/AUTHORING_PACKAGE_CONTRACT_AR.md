# عقد حزم إعداد المحتوى والاستيراد في أكاديميات

هذه الوثيقة هي العقد المشترك بين برنامج إعداد الدروس/المناهج وبين تطبيق أكاديميات. يمكن أن ينتج البرنامج محتوى لغة أو مادة مدرسية أو دورة مهنية أو مهارة حاسوبية مثل Excel. لا يتصل برنامج التحضير بقاعدة بيانات التطبيق مباشرة؛ بل يصدر حزمة موحدة قابلة للفحص والاستيراد.

## 1. بنية الحزمة

كل تصدير ينتج مجلداً أو ملف ZIP بهذه البنية:

```text
package.json
courses/
  <course-id>/
    course.json
    levels/
      <level-id>.json
concepts/                    # اختياري
  <concept-library-id>.json
media/
  manifest.json
assets/
  images/
  audio/
  video/
  documents/
  workbooks/
```

- `package.json` يربط ملف الدورة والمستويات ومكتبات المفاهيم وبيان الوسائط.
- `course.json` يحتوي المجال وتصنيف التعلم ولغات الشرح واللغات المستهدفة.
- ملفات المستوى تحتوي الوحدات والدروس والكتل مرتبة.
- `media/manifest.json` يستخدم العقد الموجود في `media-import-manifest.schema.json`.
- `assets/` يحتوي الملفات الثنائية الأصلية. لا توضع بايتات الملفات داخل JSON أو PostgreSQL.

ملف `package.json` يجب أن يطابق `content/schemas/content-package.schema.json`. ويجب أن يطابق كل ملف دورة/مستوى/درس المخطط الخاص به.

## 2. مثال تعريف دورة لغة

```json
{
  "contentDomain": "language_learning",
  "language": "ar",
  "supportedLanguages": ["ar", "tr", "en"],
  "title": {
    "ar": "تعلم اللغة التركية",
    "tr": "Türkçe öğren",
    "en": "Learn Turkish"
  },
  "description": {
    "ar": "دورة لتعلم التركية من الصفر.",
    "tr": "Türkçeyi sıfırdan öğrenin.",
    "en": "Learn Turkish from the beginning."
  },
  "learningProfile": {
    "kind": "language",
    "instructionLocales": ["ar"],
    "targetLocales": ["tr"],
    "bridgeLocales": ["en"],
    "visibleLanguages": ["ar", "tr", "en"],
    "showBridgeLanguage": true,
    "terminologyLocales": ["tr", "en"]
  }
}
```

`targetLocales` لا تقبل الإنجليزية افتراضياً أو حصرياً؛ يمكن أن تكون `tr` أو `de` أو `ja` أو أي رمز BCP-47 صالح مثل `pt-BR` أو `zh-Hans-CN`. وتحدد `instructionLocales` لغات شرح الدرس. تحدد `visibleLanguages` اللغات وترتيب عرضها للطالب، وتتحكم `showBridgeLanguage` بإظهار لغة الجسر أو إخفائها. يجب إضافة ترجمة `title` لكل لغة ظاهرة، ويمكن إضافة ترجمة `description` بالطريقة نفسها. لا يجوز للواجهة أن تعرض ترجمة بلغة أخفاها ملف الدورة لمجرد أن الترجمة المطلوبة غير متوفرة.

## 3. مثال تعريف دورة Excel أو دورة مهارية

```json
{
  "contentDomain": "office_productivity",
  "language": "ar",
  "supportedLanguages": ["ar", "en"],
  "learningProfile": {
    "kind": "office_skill",
    "instructionLocales": ["ar"],
    "targetLocales": [],
    "bridgeLocales": [],
    "terminologyLocales": ["en"]
  }
}
```

هذه الدورة لا تنشئ مفردات لغوية تلقائياً. يمكنها أن تتضمن دروساً نصية وصوراً توضيحية وملفات XLSX وتمارين تفاعلية وملفات حلول. يمكن استخدام النمط نفسه لدورات المحاسبة والبرمجة والأمن السيبراني والمهارات المهنية.

## 4. كتل الدرس والوسائط

تخزن بنية الدرس كقائمة مرتبة من الكتل. أمثلة الأنواع المدعومة في `lesson-block.schema.json`:

| النوع | الاستخدام |
|---|---|
| `text`, `rich_text`, `heading`, `quote` | شرح الدرس |
| `image` | صورة تعليمية مرجعية |
| `audio` | تسجيل صوتي مستقل |
| `audio_text` | صوت مع مقاطع/توقيت ونص |
| `video`, `pdf`, `file` | وسائط ومرفقات |
| `vocabulary_card` | بطاقة مرتبطة بمفهوم متعدد اللغات |
| `table`, `formula`, `diagram` | جداول ومعادلات ومخططات |
| `spreadsheet_exercise` | مهمة Excel مرتبطة بملف XLSX وخطواتها |
| `code`, `code_exercise` | أمثلة وتمارين برمجية |
| `interactive_activity`, `quiz_ref` | نشاط أو اختبار |

مثال مبسط لدرس لغة يجمع النص والصوت والمفردة:

```json
{
  "content": {
    "blocks": [
      {
        "id": "lesson-intro",
        "type": "rich_text",
        "text": {
          "ar": "استمع إلى الجملة ثم اقرأها.",
          "tr": "Cümleyi dinleyin ve okuyun."
        }
      },
      {
        "id": "sentence-audio",
        "type": "audio",
        "assetId": "asset-tr-sentence-0001"
      },
      {
        "id": "apple-card",
        "type": "vocabulary_card",
        "conceptId": "cpt-fr0001",
        "targetLocale": "tr",
        "sourceLocale": "ar"
      }
    ]
  }
}
```

مثال مبسط لتمرين Excel:

```json
{
  "id": "excel-practice-01",
  "type": "spreadsheet_exercise",
  "workbookAssetId": "asset-excel-sales-workbook",
  "taskSteps": [
    {"id": "step-1", "instruction": {"ar": "افتح ورقة المبيعات."}, "order": 1},
    {"id": "step-2", "instruction": {"ar": "أنشئ مجموعاً باستخدام SUM."}, "order": 2},
    {"id": "step-3", "instruction": {"ar": "نسّق النتيجة كعملة."}, "order": 3}
  ],
  "expectedResultAssetId": "asset-excel-sales-solution"
}
```

هذه أمثلة توضيحية لعقد الكتل؛ ويجب أن تتوافق الحقول الإضافية مع نوع الكتلة المحدد في JSON Schema.

## 5. مكتبة الصور لكل مفهوم

الصورة مرتبطة بـ**المفهوم** وليس بلغة الكلمة. لذلك تكون للتفاحة صورة رئيسية واحدة، وتربط بها مداخل `ar` و`tr` و`en`. أما الصوت فيمكن أن يكون خاصاً بكل لغة أو حتى بكل متحدث/لهجة.

حقول الاستيراد المهمة لكل أصل:

- `assetId`: معرّف ثابت لا يتغير عند النقل من Telegram أو iCloud إلى خادم أكاديميات.
- `kind`: مثل `image` أو `audio` أو `spreadsheet`.
- `relativePath`: مسار نسبي داخل الحزمة.
- `mimeType` و`sizeBytes` و`sha256`: للتحقق من الملف والتكرار.
- `source.provider` و`externalObjectId`: لحفظ مصدر الاستيراد للتدقيق.
- `rights.status`: حالة الملكية أو الترخيص.

لا يُنشأ أصل صورة جديد لكل ترجمة. ينشأ أصل جديد فقط إذا كان المفهوم أو الرسم مختلفاً، أو كانت صورة بديلة مقصودة.

## 6. الاستيراد من Telegram وiCloud ومصادر أخرى

كل مصدر خارجي هو **موصل نقل**؛ لا يكون هو المخزن الدائم الذي يقرأ منه تطبيق الطالب. بعد جلب الملف ينقل إلى التخزين الخاص لأكاديميات، ويُحفظ معرّفه وبصمته ومصدره في قاعدة البيانات. وبذلك لا تتعطل الدروس إذا انتهت صلاحية رابط Telegram أو تغيرت مشاركة iCloud.

سير المعالجة:

1. إنشاء دفعة استيراد مرتبطة بأكاديمية أو بمكتبة المنصة.
2. استلام ZIP أو ملفات متعددة من الموصل/الرفع المباشر.
3. فحص المسارات لمنع اجتياز المجلدات، وفحص الامتداد وMIME وتوقيع الملف والحجم وحدود فك الضغط.
4. حساب SHA-256، واكتشاف التكرار على مستوى نطاق الملكية.
5. وضع الملفات في الحجر وتسجيل عناصر الدفعة في `academy_content_import_items`.
6. قراءة البيان والتحقق من المراجع: هل كل `assetId` موجود؟ هل توجد صورة مفهوم مفقودة؟ هل ملف الصوت مربوط باللغة الصحيحة؟ هل هناك ملفات يتيمة؟
7. عرض تقرير واضح للمعدّ، ثم اعتماد الدفعة وربط الأصول بالمحتوى.
8. إبقاء الدورة مسودة إلى أن تنتهي مراجعتها ثم تنشر بإصدار معلوم.

لا يُطلب من برنامج التحضير تخزين كلمات مرور Telegram/iCloud أو أسرار المستخدم داخل ملفات الحزمة. الموصلات الموثقة تنفذ المصادقة منفصلة عن بيانات المحتوى.

## 7. عقد قاعدة البيانات

- `academy_content_documents`: مستندات المحتوى وإصداراتها وحالاتها.
- `academy_content_assets`: بيانات الملفات ومخزنها وحقوقها وفحصها.
- `academy_content_document_assets`: ربط ملف بمستند أو كتلة.
- `academy_learning_concepts` و`academy_vocabulary_entries`: المفهوم ومداخله اللغوية.
- `academy_concept_assets`: الصورة الأساسية والبدائل والأمثلة الصوتية للمفهوم.
- `academy_content_import_batches` و`academy_content_import_items`: الدفعات ونتائج الاستيراد.

توجد هياكل هذه الجداول في `20261220_zz_universal_content_authoring.sql`. لا ينبغي إنشاء جداول مختلفة للإنجليزية والتركية وExcel؛ إنما تستخدم الأنواع والعلاقات نفسها مع اختلاف قيمة المجال والكتل والأصول.

## 8. ما هو جاهز وما يحتاج إلى ربط تنفيذي

الموجود حالياً في المستودع: مخططات JSON للدورات والمستويات والدروس والكتل والمفاهيم والوسائط وبيان الاستيراد؛ ترحيل PostgreSQL للجداول العامة؛ ومحرر محتوى قائم على JSON. كما أضيف الآن تصنيف الدورة والتحقق من ملف التعلم وحزمة المحتوى.

المتبقي للتشغيل الفعلي: ربط واجهات الرفع بهذه الجداول، توسيع الرفع الآمن ليقبل الصور والصوت وXLSX، بناء موصلات Telegram/iCloud، وتنفيذ فحص الحزمة وربط الأصول واعتماد الدفعة من واجهة الإدارة. مسار رفع الوسائط الحالي ما زال يعتمد على جدول الوسائط القديم ويدعم PDF والفيديو؛ لذا لا يصح وصف استيراد الصور والصوت والحزم الخارجية بأنه مكتمل قبل إنجاز هذه الخدمات واختبارها.
