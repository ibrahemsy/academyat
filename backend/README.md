# Academiyat API

ASP.NET Core / C# API على .NET 10. PostgreSQL هو مخزن بيانات التشغيل، بينما يبقى محتوى المناهج في ملفات JSON منفصلة لكل دورة ومستوى. لا يتصل Flutter بقاعدة البيانات مباشرة.

## الواجهات المنفذة

### الحسابات والعضويات
- `POST /api/v1/auth/register` — تسجيل طالب في أكاديمية وفق سياسة التسجيل.
- `POST /api/v1/auth/login` — دخول وإصدار JWT صالح لمدة 30 دقيقة.
- `GET /api/v1/auth/me` — الملف الشخصي وعضويات الأكاديميات.
- `POST /api/v1/auth/change-password` — تغيير كلمة المرور بعد التحقق من الحالية.
- `POST /api/v1/admin/academies` — إنشاء أكاديمية وتحديد المرحلة وسياسة التسجيل (SuperAdmin).
- `POST /api/v1/admin/users` — إنشاء حساب طالب وإسناده إلى أكاديمية (SuperAdmin).
- `PUT /api/v1/admin/academies/{academyId}/members` و`GET .../members` — إدارة العضويات وطلبات الموافقة (مدير الأكاديمية).
- `PUT /api/v1/admin/academies/{academyId}/courses/{courseId}/instructors` — إسناد مدرب موجود إلى دورة (مدير الأكاديمية).

سياسات التسجيل: `open` تفعّل عضوية الطالب فوراً، و`approval` تنشئ عضوية معلّقة، و`invite_only` تمنع التسجيل العام. التسجيل العام معطّل افتراضياً حتى إعداد التحقق من البريد وإساءة الاستخدام.

### المناهج والتحرير
- `GET /api/v1/catalog/courses` — فهرس عام خفيف؛ في الإنتاج لا يعرض إلا الدورات المنشورة والمعتمدة.
- `GET /api/v1/academies/{academyId}/admin/catalog/courses` — فهرس الأكاديمية للمسؤولين والمدربين، مع حصر المدرب في الدورات المسندة إليه.
- `GET /api/v1/admin/catalog/courses` — فهرس شامل للمسودات والخاص (SuperAdmin).
- `GET /api/v1/academies/{academyId}/courses/{courseId}` و`.../levels/{levelId}` — قراءة المحتوى العام المنشور.
- `GET /api/v1/admin/academies/{academyId}/courses/{courseId}` و`.../levels/{levelId}` — قراءة المستند الكامل لأعضاء فريق الدورة المخولين.
- `POST /api/v1/admin/academies/{academyId}/courses` و`POST .../courses/{courseId}/levels` — إنشاء دورة ومستوى كمسودات (مدير الأكاديمية).
- `PUT /api/v1/admin/academies/{academyId}/courses/{courseId}` وواجهات المستوى/الدرس/الاختبار — تحرير مستندات JSON بإصدار متوقع، وإرجاع HTTP 409 عند التعارض.
- `POST .../levels/{levelId}/lessons` — إدراج درس قبل درس مرجعي أو بعده أو في نهاية الوحدة.
- `POST /api/v1/admin/academies/{academyId}/courses/{courseId}/media` و`.../levels/{levelId}/media` — رفع MP4/WebM أو PDF وربطه بالدورة أو المستوى أو الوحدة أو الدرس.
- `GET /api/v1/media/{assetId}/access` — إصدار رابط HMAC قصير العمر بعد فحص صلاحية العضو أو تسجيل الطالب.
- `GET /api/v1/media/{assetId}/stream` — بث خاص يدعم HTTP Range، ولا يخزن الوسائط في مجلد الويب العام.

مدير الأكاديمية يدير مناهج مؤسسته وأعضاءها. المدرب لا يستطيع تعديل إلا دورة مسندة إليه. SuperAdmin يستطيع الوصول إلى جميع الأكاديميات. الأدوار تُقرأ من عضوية قاعدة البيانات، ولا يمكن للطالب رفع صلاحياته من طلب API.

### ملفات الفيديو وPDF الخاصة
- `POST /api/v1/admin/academies/{academyId}/courses/{courseId}/media` — رفع ملف للدورة.
- `POST /api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/media` — رفع ملف للمستوى أو وحدة أو درس عبر حقول `unitId` أو `lessonId`.
- `GET /api/v1/media/{assetId}/access` — إصدار رابط مشاهدة/فتح مؤقت بعد التحقق من العضوية أو التسجيل.
- `GET /api/v1/media/{assetId}/stream?token=...` — بث خاص يدعم HTTP Range لتشغيل الفيديو وقراءة PDF.

الأنواع المدعومة حالياً MP4 وWebM للفيديو وPDF للمستندات. الحد الأقصى للفيديو 2GB ولـPDF مقدار 50MB، مع فحص ترويسة الملف وبصمة SHA-256 وتحديد معدل الرفع. تحفظ الملفات في `Media:Root` خارج مجلد الويب، ولا تُحفظ بايتاتها في JSON أو PostgreSQL. في النشر العام يجب ضبط `Media:PublicBaseUrl` على عنوان API عام يبدأ بـHTTPS؛ تركه فارغاً على مضيف عام يعطل إصدار روابط الوسائط بدلاً من إنشاء رابط HTTP غير آمن.

روابط الوسائط الموقعة صالحة لساعتين، وتُعاد مراجعة صلاحية المستخدم والتسجيل عند كل طلب بث. مشغل الفيديو يعرض علامة أكاديميات مرئية. هذه التدابير تقلل المشاركة غير المصرح بها لكنها لا تمنع تصوير الشاشة أو النسخ عبر أدوات خارجية بشكل مضمون.

التخزين المحلي الحالي مناسب للتطوير أو خادم API واحد فقط. لا تشغّل عدة نسخ API خلف موازن حمل باستخدام مجلدات محلية منفصلة؛ قبل التوسع العالمي يجب استبداله بمخزن كائنات خاص مشترك ومتوافق مع S3/R2، مع CDN وروابط موقعة وإدارة مفاتيح وتشفير ونسخ احتياطي.

### تعلم الطالب
- `POST /api/v1/learning/enrollments` — الالتحاق بدورة منشورة مع عضوية طالب فعالة.
- `GET /api/v1/learning/enrollments` — عرض دورات الطالب ونسب التقدم.
- `POST /api/v1/admin/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions` — جدولة رابط Google Meet بواسطة المدرب المسند أو مدير الأكاديمية.
- `GET /api/v1/learning/enrollments/{enrollmentId}/academies/{academyId}/courses/{courseId}/levels/{levelId}/live-sessions` — إظهار روابط الجلسات المجدولة للطالب ذي التسجيل الفعّال فقط.
- `PUT /api/v1/learning/enrollments/{enrollmentId}/progress` — حفظ تقدم الدرس للمستخدم والدورة نفسيهما.
- `POST /api/v1/learning/enrollments/{enrollmentId}/academies/{academyId}/courses/{courseId}/assessments/{assessmentId}/attempts` — تصحيح اختبار الدورة على الخادم.
- `POST /api/v1/learning/enrollments/{enrollmentId}/academies/{academyId}/courses/{courseId}/levels/{levelId}/assessments/{assessmentId}/attempts` — تصحيح اختبار المستوى على الخادم وحفظ المحاولة وإصدار الاختبار.

التصحيح يدعم الاختيار الواحد والمتعدد والإجابة القصيرة. مفاتيح الإجابات والتفسيرات وملاحظات المراجعة ومراجع اجتماعات Meet الخاصة لا تُرسل في استجابات المحتوى العامة.

## المحفظة والشراء من الرصيد

- `GET /api/v1/learning/wallet` — يعرض أرصدة المستخدم وآخر 50 حركة.
- `POST /api/v1/admin/users/{userId}/wallet/credits` — يسجل إضافة رصيد لطالب بواسطة SuperAdmin فقط، مع العملة والمبلغ ومرجع العملية ومفتاح idempotency.
- `POST /api/v1/learning/checkout/wallet` — يخصم صافي سعر الدورة من رصيد الطالب وينشئ الطلب المدفوع والتسجيل وربط عنصر الطلب بحركة المحفظة في معاملة واحدة. يتطلب `Idempotency-Key`.

لا يسمح المسار برصيد سالب. إذا لم يكف الرصيد أو حدث تعارض في التسجيل، تتراجع المعاملة كاملة ولا يبقى خصم جزئي. يجب ضبط `Payments:AllowedCurrencies` قبل إصدار الرصيد أو الشراء، وتظل حركات الإضافة محصورة بالإدارة حتى تنفيذ تكامل تحصيل موثوق.

## جداول PostgreSQL

تُنشأ البنية الأولى تلقائياً وبشكل idempotent عند بدء API:
- `academy_users`, `academies`, `academy_memberships`
- `academy_course_instructors`, `academy_media_assets`
- `course_enrollments`, `lesson_progress`, `assessment_attempts`
- `academy_audit_events`
- `student_wallet_accounts`, `student_wallet_transactions` (دفتر حركات المحفظة غير القابل للتعديل)

تُحفظ كلمات المرور باستخدام ASP.NET Core PasswordHasher. تسجيل الدخول وتسجيل الحساب محدودان بعدد الطلبات لكل عنوان IP، وتؤدي محاولات الدخول الفاشلة المتكررة إلى قفل مؤقت. يُنشأ SuperAdmin الأول من متغيرات البيئة فقط، ولا يُعاد تعيين كلمة مروره إذا كان الحساب موجوداً.

## الإعداد

المتغيرات الأساسية:

```sh
ConnectionStrings__Academiyat="Host=localhost;Port=5432;Database=academiyat;Username=academiyat;Password=CHANGE_ME"
Auth__SigningKey="GENERATE_A_STABLE_RANDOM_SECRET_AT_LEAST_32_BYTES"
Auth__Issuer="academiyat"
Auth__Audience="academiyat-clients"
Auth__AllowPublicRegistration="false"
BootstrapAdmin__Email="admin@example.org"
BootstrapAdmin__Password="USE_A_UNIQUE_PASSWORD_OF_AT_LEAST_12_CHARACTERS"
```

مفتاح التوقيع يجب أن يبقى ثابتاً عبر إعادة التشغيل وجميع نسخ API. في Development فقط، يُولّد مفتاح مؤقت إذا لم يُضبط؛ لذلك تُبطل الرموز بعد إعادة تشغيل API. في Production، عدم ضبط المفتاح يمنع بدء التطبيق.

## التشغيل

لتشغيل PostgreSQL يدوياً، أنشئ قاعدة `academiyat` واضبط المتغيرات ثم:

```sh
python tools/content/import_legacy_curriculum.py
python tools/content/validate_curriculum.py --expected-programming-courses 68 --expected-programming-levels 340
dotnet run --project backend/Academiyat.Api
```

أو استخدم Docker Compose من جذر المستودع؛ راجع `docs/deployment/local-compose.md`.

## حدود الإصدار الحالي وما يلزم قبل الإنتاج

### المنفذ حالياً
- تأكيد البريد الإلكتروني واستعادة كلمة المرور لهما واجهات API ورموز أحادية الاستخدام مخزنة كبصمات، وخدمة إرسال عبر Resend. لا تعمل عملية الإرسال حتى تُضبط `Email:ResendApiKey` و`Email:From` وروابط الويب في الإعدادات.
- جلسات المصادقة تدعم تدوير refresh tokens وإبطالها عند تسجيل الخروج.
- الدفع اليدوي للدورات يدعم إثبات شام كاش أو الدفع الحضوري ومراجعة الطلب من إدارة الأكاديمية، مع مفاتيح idempotency وسجل أحداث للطلب.
- محفظة الطالب تدعم عرض الأرصدة وآخر الحركات، وإضافة رصيد إدارية مقيّدة بـSuperAdmin، والشراء من الرصيد مع خصم ذري وإصدار التسجيل في معاملة PostgreSQL واحدة. حركات المحفظة محفوظة في دفتر غير قابل للتعديل، مع إعادة محاولة آمنة بمفتاح idempotency.
- خطط الاشتراك وأسعارها قابلة للإدارة داخل المنصة، وطلبات سحب المنشئين ومسارات المراجعة والدفاتر المالية للمؤسسات موجودة.
- جدولة الجلسات تحفظ رابط Google Meet الذي يقدمه مدير الأكاديمية؛ لا تنشئ اجتماع Meet تلقائياً من خلال Google API.

### غير مكتمل أو غير موصول بمزود خارجي
- إضافة رصيد المحفظة متاحة حالياً من خلال إجراء إداري معتمد فقط؛ لا توجد واجهة شحن ذاتي للطالب ولا تحويل آلي من البطاقة إلى المحفظة. لا يمكن اعتبار إضافة الرصيد عملية تحصيل مصرفي ما لم تُسجل الأموال فعلياً خارج النظام وتتم مطابقتها.
- لا يوجد تكامل بوابة بطاقات مصرفية أو معالجة Webhooks لمزود دفع، ولا تكامل Google Play Billing للاشتراكات. خطط وأسعار الاشتراك داخل الإدارة لا تعني أن التحصيل الآلي من Google Play أصبح متاحاً. إضافة رصيد المحفظة إدارية فقط حالياً، ولا يوجد شحن تلقائي للطالب.
- العمولات وتسويات المنشئين والدفاتر المالية لا تعني وجود تحويلات مالية آلية؛ دفع المستحقات الفعلي يتطلب مزوداً وإجراءات تشغيلية.
- إنشاء اجتماعات Google Meet تلقائياً غير مدمج، والتكامل الحالي يحفظ روابط الجلسات فقط.
- يلزم إضافة واجهة تشغيلية مكتملة لسجل التدقيق، ونسخ احتياطي واستعادة مجرّبين، ومراقبة وتنبيهات واختبارات حمل قبل النشر العام.

### حدود البنية الحالية
تخزين الوسائط محلي على خادم واحد؛ يلزم نقله إلى object storage/CDN مشترك قبل التوسع الأفقي، وإضافة فحص ملفات ضارة وتحويل الفيديو وحصص التخزين. ملفات PDF تفتح حالياً في عارض خارجي دون علامة مائية، ولا يمكن ضمان منع حفظها أو تصوير الشاشة.

تحرير JSON يستخدم أقفالاً داخل عملية API واحدة ومجلد ملفات محلياً. لا تشغّل عدة نسخ API ككتّاب للمحتوى قبل نقل الوثائق إلى تخزين مشترك ذي إصدارات وقفل موزع. حزمة Docker Compose الحالية مخصصة لخادم واحد، وليست طوبولوجيا نشر متعددة المناطق.
