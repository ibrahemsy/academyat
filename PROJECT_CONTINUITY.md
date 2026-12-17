# MY ACADEMY — سجل الاستمرارية والتسليم

آخر تحديث: 2026-12-18  
المستودع: https://github.com/ibrahemsy/academyat  
فرع المراجعة الحالي: `test/flutter-institution-role-access-matrix`  
طلب الدمج: [PR #303](https://github.com/ibrahemsy/academyat/pull/303)

> هذا الملف هو سجل متابعة للعمل بين الجلسات. لا يعني تسجيل بند هنا أنه نُفّذ أو اجتاز الاختبار؛ الحالة والدليل مطلوبان لكل بند.

## 1. خط الأساس المعتمد

- الواجهة: Flutter (وليس Angular).
- API الأساسي: ASP.NET Core / C# على .NET 10.
- البيانات التشغيلية: PostgreSQL خلف API.
- خدمة الذكاء التعليمي: Python مستقلة اختيارياً، ولا تتصل بقاعدة البيانات مباشرة.
- المناهج: JSON مع JSON Schemas.
- اسم المنتج: MY ACADEMY.
- اسم المطوّر: ابراهيم زينب.

## 2. آخر حالة GitHub جرى التحقق منها

- PR #303 مفتوح ومسودة (Draft)، ولم يُدمج.
- Head SHA السابق المسجل: `cc0b726f2ff2bb6b350cc1ca31870813a66d6aca` (تاريخي؛ راجع آخر قسم أدناه للحالة الأحدث).
- تشغيل Push رقم 6078 / run ID `50166913073`: فشل؛ الوظائف الست انتهت دون تسجيل أي خطوة.
- تشغيل Pull Request رقم 6079 / run ID `50166923648`: فشل بالطريقة نفسها. أُعيد تشغيل الوظائف الفاشلة، ثم فشل الإعادة أيضاً دون تسجيل خطوات.
- محاولات تنزيل سجلات الوظائف أعادت `BlobNotFound`، وبيانات الوظائف تعرض `steps=null`.
- لا توجد artifacts في التشغيل الذي تمت مراجعته.
- لذلك لا يوجد حتى الآن إثبات بناء Windows أو نجاح اختبارات Flutter/.NET/JSON/Python أو اختبارات PostgreSQL الحية.
- لا تستنتج من حالة فشل الوظائف أن الشيفرة نفسها فشلت؛ التنفيذ لم يصل إلى خطوات البناء والاختبار.

## 3. فحص workflow وعائق CI

- ملف workflow الفعلي هو `.github/workflows/academiyat-ci.yml` (وليس `ci.yml`).
- يحتوي workflow على وظائف `validate-json`, `build-api`, `analyze-flutter`, `test-learning-ai`, `build-windows`, و`build-ios`.
- توجد خطوات بناء Flutter Web وAndroid ضمن وظيفة `analyze-flutter`، وخطوة بناء Windows ضمن `build-windows`، مع إعداد رفع artifacts.
- فحص `ACADEMIYAT_API_URL` يجري داخل خطوات البناء لاحقاً؛ لا يفسر وحده فشل الوظائف قبل أول خطوة.
- تم إعادة تشغيل الوظائف الفاشلة في run #6079؛ GitHub قبل طلب الإعادة، لكن التشغيل عاد وفشل قبل الخطوات.
- أضيف تعليق متابعة بالأدلة إلى [Issue #6](https://github.com/ibrahemsy/academyat/issues/6) بتاريخ 2026-12-18.
- الاستنتاج الحالي: العائق في بدء وظائف GitHub Actions/runner أو خدمة Actions؛ السبب الدقيق غير مثبت من البيانات المتاحة. يلزم فحص runner availability والاستخدام والفوترة وإعدادات المستودع/الحساب.
- يلزم أيضاً ضبط متغير Actions باسم `ACADEMIYAT_API_URL` بعنوان HTTPS حقيقي قبل نجاح بناءات الإصدار، لكنه ليس تفسيراً مثبتاً لفشل ما قبل الخطوات.
- لا تُخزّن أسراراً أو رموز وصول في هذا الملف أو في Git.

## 4. فجوات منتج مؤكدة ما زالت مفتوحة

### Issue #289 — استعادة كلمة المرور والتحقق من البريد
- واجهة Forgot Password الحالية معاينة محلية وليست تدفقاً متصلاً بالخادم.
- لا يوجد reset challenge حقيقي أو تحقق بريد مثبت.
- المطلوب: رموز عشوائية أحادية الاستخدام، تخزين hash فقط، انتهاء صلاحية وحد للمحاولات وإعادة الإرسال، رسائل لا تكشف وجود الحساب، مزود بريد مضبوط، إبطال الجلسات بعد تغيير كلمة المرور، وربط Flutter بالـAPI واختبارات PostgreSQL وFlutter.

### Issue #304 — مالية المؤسسات والتسويات
- دور المؤسسة المالي موجود، لكن لا توجد منظومة دفتر أستاذ مؤسسي متكاملة.
- المطلوب: حسابات وقيود غير قابلة للتعديل، إسناد الإيرادات للأكاديميات المرتبطة، تسويات ومدفوعات يدوية واستردادات، idempotency، سجل تدقيق، عزل المستأجر، API وشاشات Flutter واختبارات صلاحيات.

## 5. بوابة التسليم — لا تُعلن النسخة نهائية قبل اجتيازها

- [ ] مراجعة كل أدوار المستخدمين ومساراتهم وصلاحيات API وFlutter.
- [ ] تنفيذ Issue #289 واختبار دورة استعادة كلمة المرور والبريد فعلياً.
- [ ] تنفيذ Issue #304 واختبار عزل بيانات المؤسسات والتسويات.
- [ ] تشغيل `flutter pub get`, `flutter analyze`, `flutter test`.
- [ ] تشغيل `dotnet restore`, `dotnet build`, `dotnet test`.
- [ ] تشغيل تحقق JSON والمناهج.
- [ ] تشغيل اختبارات PostgreSQL على قاعدة اختبار نظيفة، بما فيها migrations والعزل والصلاحيات.
- [ ] تشغيل اختبارات خدمة Python.
- [ ] بناء Windows وإرفاق artifact قابل للتنزيل واختباره على Windows.
- [ ] بناء Web وAndroid؛ وبيان متطلبات توقيع iOS إن كان ضمن التسليم.
- [ ] إعداد دليل استخدام PDF ودليل تثبيت/نسخ احتياطي/استعادة.
- [ ] مراجعة الأسرار والإعدادات وعدم وجود مفاتيح حقيقية داخل المستودع.
- [ ] دمج PR بعد نجاح المراجعة والاختبارات فقط.

## 6. قواعد العمل بين الجلسات

1. اقرأ هذا الملف أولاً ثم افحص حالة GitHub الحالية؛ لا تعتمد على أرقام تشغيل قديمة.
2. لا تدّعِ تنفيذ اختبار إذا لم توجد نتيجة تشغيل فعلية.
3. لا تدمج PR مسودة ولا تتجاوز فشل CI.
4. لا تنشئ إصداراً أو رابط تنزيل وهمياً؛ يجب التحقق من وجود artifact فعلي.
5. حدّث هذا السجل بعد كل تغيير مع commit SHA والدليل والنتيجة.
6. احتفظ بالتقنيات المعتمدة ولا تستبدل Flutter بـ Angular.


## 7. تحديث تحقق الاستمرارية — 2026-12-18

- Head PR #303 الحالي الذي تمت مراجعته: `07b8e34501435e24d0972856fd8423f2d52daa15`.
- تشغيل Pull Request رقم #6083، run ID `50167401110`: انتهى بالفشل.
- الوظائف الست (`build-ios`, `build-windows`, `build-api`, `validate-json`, `analyze-flutter`, `test-learning-ai`) انتهت دون أي خطوات تنفيذ مسجلة؛ تعرض بياناتها `steps: []` و`runner_id: 0`.
- هذا لا يثبت وجود خطأ في الشيفرة، لأن أوامر البناء والاختبار لم تظهر ضمن خطوات منفذة. ولا يحدد السبب الجذري لتعذر بدء الوظائف.
- Issue #289 (استعادة كلمة المرور والتحقق من البريد) وIssue #304 (الدفتر المالي المؤسسي والتسويات) ما زالتا مفتوحتين.
- PR #303 ما زال مفتوحاً ومسودة وغير مدمج. لا توجد أدلة جديدة على artifacts أو إصدار قابل للتنزيل.
- تم تحديث `docs/PROJECT_PROGRESS.md` بالتفاصيل نفسها في commit منفصل. لا تعتبر تحديث هذا السجل أو سجل التقدم دليلاً على اكتمال التطبيق.

**قرار التسليم لا يتغير:** النسخة النهائية غير جاهزة حتى تنفيذ الفجوات، ونجاح اختبارات Flutter و.NET وPostgreSQL وJSON وPython، وإنتاج حزمة Windows فعلية قابلة للتنزيل والتحقق.


## 8. نتيجة اختبار تخصيص Runner — 2026-12-18

- ظهر تشغيل Runner Smoke Test رقم #1، run ID `50168080794`، وانتهى بـ `failure`.
- ظهر بالتزامن تشغيل Academiyat CI رقم #6088، run ID `50168080549`، وانتهى بفشل الوظائف الست.
- بيانات Job الخاصة باختبار Smoke والوظائف الست لا تحتوي على خطوات تنفيذ (`steps: null`).
- محاولة قراءة سجل Job لاختبار Smoke (job ID `154708500887`) أعادت `404 BlobNotFound`؛ لم نحصل على سجل يحدد سبب الفشل.
- النتيجة: الاختبار المستقل نُفّذ كتشغيل Actions لكنه لم يقدم دليلاً على وصول Runner إلى خطوة shell. لا يمكن تحديد هل السبب إعدادات الحساب/الفوترة/حدود الإنفاق أو صلاحيات Actions أو توفر الخدمة أو قيد آخر.
- المطلوب من مالك المستودع: فتح تفاصيل تشغيل Runner Smoke Test في واجهة Actions ومراجعة run annotations والتفاصيل، ثم مراجعة Actions permissions وBilling/spending controls من واجهة GitHub. لا تشارك معلومات دفع أو أسرار.
- لم يتغير كود التطبيق أو إعدادات الحساب، ولم يتم دمج PR #303 أو إنشاء إصدار.
- يظل PR #303 مفتوحاً كمسودة وغير مدمج. لا يوجد artifact أو إصدار مثبت. تظل فجوات Issue #289 وIssue #304 قائمة.

**بوابة العمل التالية:** حل عائق Runner بناءً على رسالة GitHub الفعلية، ثم إعادة Smoke Test والتحقق من وصوله إلى shell step، وبعد نجاحه فقط إعادة تشغيل CI الكامل. لا تُعلن جاهزية النسخة النهائية قبل نجاح الاختبارات والبناء وإنتاج حزمة Windows قابلة للتحقق.


## 9. تحديث بعد مراجعة صفحة Actions المقدمة من مالك المستودع — 2026-12-18

- تأكد تشغيل Academiyat CI رقم #6090 (run ID `50168122302`) على commit `fdc0f93c2118ae2c8ac299b3a06034b94e50c1ff` وانتهى بالفشل.
- الوظائف الست كلها فشلت، وبيانات كل وظيفة تعرض `steps: null`.
- صفحة Actions التي أرسلها المالك تعرض أيضاً فشل التشغيل المرتبط بمزامنة PR رقم #6091.
- إعادة محاولة تنزيل سجلات الوظائف الست في #6090 وسجل Smoke Test أعادت `404 BlobNotFound`؛ لا تتوفر رسالة الخطأ الفعلية عبر التكامل الحالي.
- تصحيح للسجل السابق: Smoke Test لم يعد معلقاً؛ ظهر كتشغيل #1 وانتهى بالفشل، كما هو موثق في القسم 8.
- لا دليل على وصول أوامر Flutter/.NET/JSON/Python إلى التنفيذ. لذلك لا نغيّر كود التطبيق بناءً على هذه النتائج، ولا نكرر التشغيل قبل معرفة خطأ بدء الوظيفة.
- المطلوب: فتح Actions → Runner Smoke Test → run #1 → الوظيفة الفاشلة، ثم نسخ نص الخطأ الأحمر أو تفاصيل annotations. ومراجعة Settings → Actions → General وإعدادات Billing/spending من حساب مالك المستودع دون مشاركة أي معلومات دفع أو أسرار.

الحالة: PR #303 مفتوح كمسودة وغير مدمج؛ لا توجد حزمة Windows أو artifacts مثبتة؛ النسخة النهائية غير جاهزة.


## 10. السبب الجذري المؤكد لتعطل GitHub Actions — 2026-12-18

أرسل مالك المستودع نص Annotation الفعلي من GitHub:

`The job was not started because recent account payments have failed or your spending limit needs to be increased. Please check the 'Billing & plans' section in your settings`

إذن السبب المؤكد هو قيد متعلق بمدفوعات حساب GitHub أو حد الإنفاق الخاص به. GitHub لم يبدأ الوظائف؛ لذلك لا يجوز تفسير فشل CI على أنه خطأ في كود Flutter أو Backend، ولا توجد نتيجة تثبت نجاح البناء أو الاختبارات.

**إجراء مالك الحساب:**
1. GitHub Settings → Billing & plans.
2. مراجعة حالة المدفوعات ومعالجة أي دفعة مرفوضة/مستحقة من واجهة GitHub الرسمية، أو مراجعة حد إنفاق Actions وتعديله عند الحاجة.
3. التأكد من الحساب أو المؤسسة المالكة للمستودع ومن ميزانية Actions.
4. بعد إزالة القيد، تشغيل Runner Smoke Test أولاً والتأكد من ظهور `RUNNER_SMOKE_TEST_OK`، ثم تشغيل Academiyat CI كاملاً.

لم أطلع على إعدادات الفوترة ولم أغيرها. لم يتغير كود التطبيق في هذا التشخيص. PR #303 ما زال مفتوحاً كمسودة وغير مدمج. لا توجد بعد حزمة Windows أو artifacts أو إصدار نهائي مثبت.

**بوابة الاستئناف:** لا نعيد محاولات البناء قبل أن يزيل مالك الحساب قيد الدفع/الإنفاق. بعد ذلك نتحقق من Runner ثم ننفذ اختبارات المشروع الفعلية ونصلح أي أخطاء برمجية تظهر.


## 11. سكربت التحقق المحلي على Windows — 2026-12-18

- أُضيف الملف `tools/ci/verify-local.ps1` في commit `e285c983f25b91d41c5bdc1c1c284e9fc5016c30`.
- الغرض: تشغيل خطوات تحقق المشروع على Windows دون الاعتماد على GitHub-hosted runners: فحص الأدوات، تحويل المناهج واختبارها والتحقق منها، بناء API واختباراته، Flutter pub get/test/analyze، تدقيق الاعتماديات وقت التشغيل، واختبارات خدمة Learning AI.
- عند توفير `ACADEMIYAT_API_URL` حقيقي يبدأ بـ HTTPS، ينشئ السكربت ملفات Windows اللازمة ثم ينفذ إصدار Windows Release. لا يضع عنواناً وهمياً داخل التطبيق.
- اختبارات PostgreSQL الحية لا تعمل إلا عند توفير `ACADEMIYAT_TEST_CONNECTION_STRING` لقاعدة اختبار يمكن التخلص منها؛ وإلا يسجلها السكربت كاختبار متجاوز ولا يعلن اكتمال التحقق.
- السكربت يحفظ تقرير PowerShell Transcript داخل `artifacts/local-verification` ويعيد exit code مختلفاً عند الفشل أو عند وجود اختبارات متجاوزة.
- **حالة التحقق:** أُنشئ السكربت وحُفظ في GitHub فقط. لم يُشغّل على جهاز Windows الخاص بالمالك، ولم يُثبت بعد نجاح صياغته أو تنفيذ أوامره. لا يُعدّ هذا دليلاً على نجاح البناء أو الاختبارات.
- لا يتغير وضع PR #303: مفتوح كمسودة وغير مدمج. لا يوجد artifact Windows مثبت أو إصدار نهائي.



## 12. مزامنة اختبار استعادة كلمة المرور وسكربت Windows — 2026-12-18

- أثناء مراجعة ملفات الاختبارات، ظهر أن هناك اختباراً قديماً في `frontend/academiyat_app/test/screens/forgot_password_page_test.dart` ما زال يتوقع تدفق المعاينة السابق (إدخال بريد ورمز وكلمة مرور ونجاح محلي)، بينما الشاشة الحالية تمنع هذا المسار الوهمي وتعرض بوضوح أن الاستعادة غير متاحة حتى ربط الخادم.
- تم تحديث الاختبار القديم ليطابق السلوك الآمن الحالي، ويختبر أيضاً زر العودة إلى المسار السابق. commit: `e1bac574a74a7cf57d64b92c28902cc7bb8c3683`.
- هذا إصلاح لتعارض اختبار UI مع الشاشة الحالية فقط؛ **لا يعني أن ميزة استعادة كلمة المرور قد نُفذت**. ما زال Issue #289 مفتوحاً: لا يوجد endpoint لإصدار/استهلاك challenge، ولا مزود بريد فعلي، ولا اختبارات تكامل حية لهذا المسار.
- تم تعديل ترتيب سكربت `tools/ci/verify-local.ps1` ليطابق Workflow Windows: إنشاء ملفات Windows أولاً، ثم `flutter pub get`، ثم التحليل والاختبارات والبناء. commit: `a1e83b558c1eb5fc00149fda543ef7d0fed0ba44`.
- لم يتم تشغيل Flutter tests أو PowerShell على Windows في هذه الجلسة. لا توجد نتيجة نجاح مؤكدة؛ يلزم تشغيل CI بعد إزالة قيد GitHub Billing أو تنفيذ السكربت محلياً.
- PR #303 يبقى مفتوحاً كمسودة وغير مدمج، ولا توجد حزمة إصدار جديدة.



## 13. مراجعة تدفق الهوية واستعادة الحساب — 2026-12-18

- تمت مراجعة `backend/Academiyat.Api/Program.cs` و`backend/Academiyat.Api/IdentityStore.cs` وملف مشروع API على فرع `test/flutter-institution-role-access-matrix`.
- تأكد وجود تسجيل الدخول والتسجيل وتدوير refresh tokens وتغيير كلمة المرور للمستخدم المسجل دخوله. تخزين كلمة المرور يستخدم `Microsoft.AspNetCore.Identity.PasswordHasher<AcademyUser>`، وليس تخزيناً نصياً مباشراً.
- تغيير كلمة المرور الحالي ينفذ تحديث كلمة المرور وإبطال جميع سجلات `auth_refresh_sessions` ضمن transaction واحدة؛ هذه آلية قائمة يمكن إعادة استخدامها عند تصميم إعادة التعيين.
- جدول `academy_users` يتضمن `email_confirmed`، لكن المراجعة لم تجد مسار API لإصدار/استهلاك تحدي تحقق البريد أو إعادة تعيين كلمة المرور. لا توجد في `Program.cs` مسارات `forgot` أو `reset-password` في النسخة التي تمت مراجعتها.
- **لم تتم إضافة endpoint شكلي أو إرسال بريد وهمي.** تنفيذ #289 يحتاج أولاً تحديات one-time آمنة ومخزنة كـ hash، expiry/attempt limits/throttling، استهلاكاً ذرياً للتحدي، وإبطال refresh sessions، إضافة إلى مزود بريد حقيقي مضبوط من البيئة واختبارات PostgreSQL.
- ملفات المراجعة وقت الفحص: `Program.cs` blob `6ac05f3aad7b32e472ea2b4c59a7254ae2a49eaa`، `IdentityStore.cs` blob `0761e76b4d8d2deea1aab90d6beac29540bf442c`، `Academiyat.Api.csproj` blob `10d4d0595c89daa597e30e33dcb84f73246cd92d`.
- رأس PR #303 الذي تمت مراجعته: `4d496ea7e07b351a0f5a7d839cfde4a2650db2a0`. لا توجد اختبارات أو build منفذة في هذه المراجعة؛ قيد GitHub Actions المرتبط بالفوترة ما زال يمنع تشغيل runners. PR يبقى مفتوحاً كمسودة وغير مدمج.


## 14. تدقيق فجوة المالية المؤسسية #304 — 2026-12-18

- تمت مراجعة `Program.cs` و`InstitutionStore.cs` وواجهة `institution_workspace_page.dart`، إضافة إلى migrations الثلاث الخاصة بتأسيس المؤسسة ودورة الدعوات وفهارس التقارير.
- API المؤسسة يوفّر حالياً الملف الشخصي، الدعوات، الأعضاء، نقل/استعادة الملكية، ربط الأكاديميات، والتقارير الأكاديمية. لم يظهر أي route مالي مؤسسي.
- migrations المؤسسة تنشئ `institutions` و`institution_memberships` و`institution_academies` و`institution_audit_events`؛ ولا تنشئ حسابات مالية أو ledger أو فواتير أو تسويات مؤسسية.
- واجهة مساحة المؤسسة تسمح باختيار `institution_finance` كدور عند الدعوة، لكن مراجعة الصفحة لم تجد شاشة ledger أو معاملات/فواتير/تسوية مالية خاصة بالمؤسسة. وجود دور في قائمة الاختيار لا يعني أن سير العمل المالي موجود.
- توجد وظائف مالية أخرى على مستوى المنصة/المبدع؛ لا يجوز اعتبارها بديلاً عن مالية المؤسسة أو إعادة استخدامها دون عزل tenant وتفويض صريح.
- لذلك تبقى Issue #304 فجوة وظيفية فعلية. لم أضف جداول أو endpoints مالية جزئية لأن التصميم يجب أن يحدد أولاً مصدر الأموال، نسب إسناد الإيراد للأكاديمية/الدورة، وربط المدفوعات اليدوية/الاستردادات مع منع التكرار وقيود العملة.
- لا توجد اختبارات أو migrations جديدة في هذه المراجعة، ولم يتم تشغيل PostgreSQL أو Flutter/.NET tests. رأس PR عند بداية هذا التدقيق: `20a4ec60b380b1bffadefbdb85644c7a2412fadc`.


## Transfer and build handover snapshot — 2026-12-18

- Current Flutter package: `frontend/academiyat_app`; root `pubspec.yaml` is a separate `turkishly` package and must not be used to build MY ACADEMY.
- Repository tree snapshot contains 43 Dart screen source files and 60 Dart test files under the MY ACADEMY Flutter package. These are file counts only, not proof of complete role coverage or passing tests.
- In the inspected tree, Web platform scaffolding is committed; Windows, Android and iOS platform directories are absent and generated by the relevant Flutter tooling/workflows.
- The root also contains legacy standalone HTML/Firebase/Supabase-related assets. They are not the current Flutter/.NET runtime entry point; preserve and audit them separately rather than treating them as the current application or deleting them without review.
- Added `docs/TRANSFER_TO_NEW_GITHUB_ACCOUNT.md` with Git-history-preserving mirror and branch-only transfer instructions, environment/secrets recreation, platform prerequisites, build commands, and release gates.
- Added `tools/prepare-github-transfer.ps1` to create a clean-branch source ZIP plus commit manifest. It requires a clean working tree, checks the expected branch and required files, and blocks tracked private `.env` files while allowing the committed `.env.example` template.
- The archive helper was source-reviewed only; it has not been executed in PowerShell. No build/test result is claimed.
- PR head at the start of this handover update: `f9de67421031ec37aadddcad16b9e74f0f17d2d0`.


Transfer handover final synchronization: the reviewed PR head before this synchronization was `c68c83710a339f0a25bb55d059809f63d9244f32`. Transfer guide, inventory snapshot, and archive helper are committed on this branch. No local PowerShell execution or build was performed.


## 15. تصحيح مراجع سجل التسليم — 2026-12-18

- تمت قراءة Git ref مباشرةً؛ رأس الفرع قبل هذا التحديث هو `4d496ea7e07b351a0f5a7d839cfde4a2650db2a0`، وحالة PR #303 هي open/draft/unmerged.
- صُححت حقول القالب الحرفية عبارة القالب غير المستبدلة في سجل تدقيق الهوية إلى SHA الفعلي الذي تمت مراجعته.
- بعض سجلات المزامنة الأقدم تحتفظ عمداً بـ SHA التاريخي وقت كتابتها؛ لا ينبغي تفسيرها على أنها رأس الفرع الحالي.
- لا تتضمن هذه الخطوة أي تعديل برمجي أو تشغيل اختبارات أو بناء.


## 16. مصفوفة واجهة مساحة المؤسسة — تدقيق مصدر 2026-12-18

تمت مراجعة `HomeRoleAccess` و`InstitutionWorkspacePage` و`InstitutionStore` وخرائط مسارات المؤسسة في `Program.cs`، مع اختبار المصدر `home_role_access_test.dart`.

- فتح مساحة المؤسسة: تقبل الواجهة خمسة أدوار عضوية فقط عند نشاط المؤسسة والعضوية معاً: `institution_owner`, `institution_admin`, `institution_academic_manager`, `institution_finance`, `institution_viewer`. العضوية ذات المعرّف الفارغ/المسافات أو الحالة غير النشطة لا تمنح المساحة.
- الدعوات: واجهة الوصول تسمح بعرض شاشة الدعوة عند وجود دعوة مؤسسية ذات معرّف ودور مسموح؛ مصدر قائمة الدعوات في API يرشّح فعلياً `pending` وغير المنتهية والمؤسسات النشطة، كما أن قبول الدعوة يتحقق من الحالة والانتهاء ونشاط المؤسسة في SQL.
- إدارة الأعضاء: الواجهة تعرض الدعوة/إعادة الإرسال/سحب العضوية لمالك المؤسسة ومديرها فقط. نقل الملكية مقصور في الواجهة على المالك، ويُعرض للمدير النشط المرشح فقط.
- ربط الأكاديميات وفك الارتباط: الواجهة تسمح بها للمالك والمدير والمدير الأكاديمي. المالية والمطّلع لا يحصلان على أزرار التعديل هذه.
- التقارير الأكاديمية: مساحة المؤسسة تجهّز تقارير النظرة العامة والدورات والتقدم والأداء والاتجاهات؛ هذا لا يثبت وجود دفتر مالي أو فواتير أو تسويات، وما زالت فجوة المالية المؤسسية #304 قائمة.
- اختبارات `HomeRoleAccess` تغطي الأدوار الخمسة، الحالات غير النشطة، المعرّف غير الصحيح، الدعوات المشوهة، وقيود صلاحيات الأكاديمية. هذه مراجعة للمصدر والاختبارات المكتوبة، وليست نتيجة تشغيل للاختبارات.
- تنبيه أمني: فلاتر الواجهة ليست حدّ التفويض النهائي. يجب أن تبقى كل عملية API محمية بفحص الدور والعضوية ونطاق المؤسسة داخل الخادم/SQL؛ لم أعتبر إخفاء الزر إثباتاً كافياً للتفويض.
- هذه الخطوة تدقيق وتوثيق فقط؛ لم تتغير شيفرة التطبيق ولم يتم تشغيل Flutter أو .NET أو PostgreSQL tests.


## 17. إصلاح تأخر ظهور مساحات الأدوار — 2026-12-18

### نتيجة تدقيق التنقل
- `AcademiyatHomePage` يبني روابط المساحات من `/api/v1/auth/me` عبر `HomeRoleAccess`؛ لا تُعرض مساحات الأدوار قبل وصول ملف الحساب، وهذا سلوك fail-closed مقصود.
- الطالب: لوحة التعلم والطلبات/المدفوعات عند وجود الدور العام أو عضوية طالب نشطة.
- المدرّس: مساحة المدرّس عند عضوية `instructor` أو `academy_admin` النشطة؛ مساحة الأكاديمية تظهر لمدير الأكاديمية أو المشرف العام.
- المؤسسة: مساحة المؤسسة عند عضوية مؤسسية نشطة بأحد الأدوار الخمسة المسموح بها، أو وجود دعوة pending مرجعة من الخادم.
- المنشئ: شاشة إنشاء/إدارة مساحة المنشئ وملف المدرّس والاعتمادات تظهر للمستخدم المسجل؛ شاشة المالية تظهر فقط إذا أعاد API وجود مساحة منشئ حالية.
- المشرف العام: لوحة الإدارة والتقارير وطلبات الدفع لا تظهر إلا عند `super_admin`.

### إصلاح منفذ
- قبل التعديل، كان `AcademiyatHomePage._loadAccountCapabilities()` ينتظر `hasCreatorWorkspace()` قبل وضع ملف المستخدم في الحالة، مع أن هذا الفحص اختياري وقد يستغرق حتى مهلة HTTP. بذلك يتأخر إظهار روابط الطالب والمدرّس والإدارة والمؤسسة بسبب خدمة المنشئ.
- في `frontend/academiyat_app/lib/screens/catalogue/home_page.dart` تم نشر ملف الحساب والصلاحيات فور وصول `/auth/me`، ثم فحص مساحة المنشئ وتحديث رابط المالية بشكل مستقل. فشل خدمة المنشئ لم يعد يحجب المساحات الأخرى.
- commit الإصلاح: `e9ca38adc29049c2c0d29573434f529bccfdb513`.
- لم يتم تشغيل Flutter tests/analyze أو build في هذه البيئة؛ الإصلاح مراجَع من المصدر فقط حتى الآن.


### اختبار انحدار لإصلاح تحميل المساحات
- أُضيف حقنا اعتماد اختياريان إلى `AcademiyatHomePage`: `loadCurrentUser` و`loadCreatorWorkspace`، مع إبقاء `AuthService` الافتراضي دون تغيير للمستخدم النهائي.
- أُضيف اختبار widget في `frontend/academiyat_app/test/screens/home_page_test.dart` يحجز نتيجة فحص مساحة المنشئ باستخدام `Completer` ويتحقق من ظهور لوحة الطالب والطلبات قبل اكتمال الفحص، ثم ظهور رابط المالية بعد إرجاع وجود مساحة منشئ.
- commits: حقن الاعتمادات `ef134049edad39f9dad5fceba6d3f096ac8288ea`؛ اختبار الانحدار `584ce7d375b1890b8ca452ca7feeb7a354598b53`.
- الاختبار أُضيف إلى المصدر ولم يُنفذ محلياً بعد.


## 18. تشديد التحقق من معرّف الأكاديمية في صلاحيات الواجهة — 2026-12-18

- أثناء تدقيق `HomeRoleAccess` وُجد أن عضوية `academy_admin` النشطة تُضيف `academyId` إلى مجموعة صلاحيات الدفع بمجرد أن تكون القيمة غير فارغة؛ لذلك كانت القيمة المكوّنة من مسافات فقط تُعامل كمعرّف صالح.
- تم تعديل `frontend/academiyat_app/lib/services/home_role_access.dart` لرفض المعرّفات الفارغة بعد `trim()`، وتخزين المعرّف بعد تطبيعه.
- أضيف اختبار انحدار في `frontend/academiyat_app/test/services/home_role_access_test.dart` يغطي null والسلسلة الفارغة والمسافات فقط، ويتحقق أيضاً من تطبيع المعرّف المحاط بمسافات.
- commits: إصلاح المصدر `9b87f3cd1e8a6c78a3b79b1e9df581d3d9dd9d85`؛ اختبار الانحدار `3584c4fb63bf335889cf7ed6e7054987013310d3`.
- هذا المرشح للواجهة ليس حد التفويض الأمني؛ يجب أن تستمر API وقاعدة البيانات في فرض صلاحيات الأكاديمية على كل طلب.
- لم يتم تشغيل Flutter test أو analyze أو build؛ التغيير والاختبار أُضيفا إلى GitHub ولم يُثبت نجاح التنفيذ.
