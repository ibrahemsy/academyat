# تشغيل أكاديميات محلياً على Windows

هذه الحزمة تشغّل **التطبيق الحقيقي المتصل بالخادم وقاعدة البيانات** على جهاز Windows واحد. ليست نسخة عرض ببيانات اصطناعية. تشمل واجهة Windows وواجهة Web وخادم .NET 10 وقاعدة PostgreSQL 17 وملفات المناهج.

## المثبّت التلقائي بنقرة واحدة

يتوفر ملف `Academiyat-Setup-Windows-x64.exe` ضمن مخرجات البناء الموثّق في GitHub Actions. يضم الملف حزمة التطبيق المبنية (Windows وWeb و.NET API والمناهج)، ويقوم بنسخها إلى `%ProgramData%\Academiyat` ثم:

1. يتحقق من Windows 10/11 x64 والذاكرة الافتراضية وتفعيل المحاكاة الافتراضية في BIOS/UEFI.
2. يفعّل ميزات WSL 2 ويطلب إعادة تشغيل Windows عند الحاجة.
3. ينزّل Docker Desktop ويشغّله إذا لم يكن موجوداً.
4. ينزّل صور PostgreSQL 17 و.NET 10 ASP.NET وNginx عبر Docker Compose.
5. ينشئ إعدادات محلية ومفتاح توقيع وكلمة مرور قاعدة البيانات وحساب SuperAdmin الأول، ثم يشغّل الخدمات وينشئ اختصارات التشغيل العادية في قائمة ابدأ.

لا يحتاج الجهاز إلى تثبيت Flutter أو .NET SDK أو PostgreSQL أو Git بصورة منفصلة. يتطلب أول إعداد اتصالاً بالإنترنت، وقد يعرض Docker Desktop شروط استخدامه لأول تشغيل يجب على المستخدم قراءتها وقبولها. إذا طُلبت إعادة تشغيل Windows، استخدم اختصار **Academiyat - Complete Setup** من قائمة ابدأ بعد إعادة التشغيل. لا يحذف إلغاء تثبيت واجهة المثبّت قاعدة البيانات أو الوسائط المحفوظة في `%ProgramData%` وDocker volumes.

## المتطلبات

- Windows 10 Pro/Enterprise/Education 22H2 (build 19045) أو Windows 11 بالإصدار 23H2 (build 22631) أو أحدث.
- نظام 64-bit، وذاكرة RAM لا تقل عن 8 GB، ومساحة حرة لا تقل عن 12 GB على قرص النظام.
- دعم SLAT في المعالج وتفعيل Intel VT-x أو AMD-V من BIOS/UEFI.
- صلاحية مسؤول Windows لتفعيل WSL 2 وتثبيت Docker Desktop عند الحاجة.
- اتصال إنترنت في الإعداد الأول لتنزيل Docker Desktop وصور الخدمات.

لا يلزم تثبيت Flutter أو .NET SDK أو PostgreSQL أو Nginx أو Git يدوياً عند استخدام ملف Setup.exe؛ فالمثبّت يجهّز هذه المكونات ضمن الحزمة أو عبر Docker Compose. قبول شروط Docker Desktop لأول تشغيل يبقى إجراءً يوافق عليه المستخدم بنفسه.

## التثبيت التلقائي (الموصى به)

1. شغّل `Academiyat-Setup-Windows-x64.exe` بصلاحية مسؤول Windows.
2. اتبع المعالج. سيقوم المثبّت بتجهيز التطبيق وWSL 2 وDocker Desktop وسحب صور PostgreSQL و.NET 10 وNginx.
3. قد يطلب Windows إعادة التشغيل بعد تفعيل WSL 2. بعد إعادة التشغيل افتح قائمة ابدأ واختر **Academiyat - Complete Setup** لإكمال التثبيت.
4. عند أول تشغيل، قد يعرض Docker Desktop شروط الاستخدام؛ اقرأها ووافق عليها في نافذة Docker Desktop حتى يبدأ المحرك.
5. أدخل بريد حساب SuperAdmin الأول عندما يطلبه المثبّت. ستُحفظ بيانات الدخول في `%ProgramData%\Academiyat\FIRST_LOGIN.txt`.

روابط التشغيل:

- Web: http://localhost:8081
- API: http://localhost:8080
- Windows: من اختصار **Academiyat for Windows** في قائمة ابدأ.

## التثبيت اليدوي من الحزمة المضغوطة

هذه الطريقة للمسؤول الذي لديه Docker Desktop وDocker Compose v2 مثبتان ويعملان مسبقاً.

1. فك ضغط الحزمة كاملة في مجلد ثابت، مثل `C:\Academiyat`.
2. افتح PowerShell داخل المجلد.
3. نفّذ:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\install-local.ps1
```

ينشئ المثبّت كلمات مرور عشوائية لقاعدة البيانات ومفتاح JWT وحساب SuperAdmin الأول، ثم يشغّل الخدمات. تُحفظ بيانات الدخول الأولى في `FIRST_LOGIN.txt`؛ احتفظ بها بشكل آمن واحذف الملف بعد حفظها في مدير كلمات المرور.

## التشغيل

- Web: http://localhost:8081
- API: http://localhost:8080
- Windows: شغّل `windows\academiyat_app.exe`

لإيقاف الخدمات:

```powershell
docker compose --env-file .env -f docker-compose.local.yml down
```

إعادة تشغيل الخدمات لا تحذف قاعدة البيانات. لا تستخدم `down -v` إلا إذا كنت تريد حذف بيانات PostgreSQL نهائياً.

## إعدادات غير مفعلة افتراضياً

- البريد الإلكتروني: يحتاج مفتاح Resend ومرسل موثّق.
- الدفع اليدوي: يحتاج إضافة رموز العملات التي تقبلها المؤسسة إلى `.env` ثم إعادة تشغيل API.
- بوابات البطاقات وGoogle Play Billing لا تُفعّل بمجرد إدخال العملات، وهي تحتاج تكامل مزوّد دفع مستقل.
- توصيات خدمة الذكاء التعليمي تبقى معطلة حتى نشر خدمة AI وتفعيلها بإعدادات صحيحة.

## حدود هذه الحزمة

هذه حزمة تشغيل محلية لجهاز Windows واحد. لا تنشر API على الإنترنت ولا تفتح منفذ PostgreSQL. نسخة Windows وWeb تتصلان بخادم `localhost`؛ لذلك لا تستخدم هذه الحزمة لتثبيت Android على هاتف أو iOS. توزيع الهاتف على المستخدمين يتطلب API عاماً عبر HTTPS، وإعدادات شبكة مناسبة، ثم بناء وتوقيع Android وiOS بمفاتيح النشر الخاصة بك.

للنشر العام، استخدم وثائق `docs/deployment/local-compose.md` و`docs/deployment/android-release.md`، واضبط عنوان API العام وشهادات التوقيع ومفاتيح مزوّد البريد والدفع قبل اعتماد إصدار المتجر.
