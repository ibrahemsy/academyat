# تشغيل وبناء تطبيق أكاديميات محلياً على Android

## الحد الأدنى المدعوم

الحد الأدنى لأجهزة Android هو **Android 6.0 Marshmallow (API 23)**. يجب أن يطابق أي APK ناتج هذا الحد، ولا يجوز خفض `minSdk` إلى API 21 أو 22.

## البنية المحلية

- تطبيق Flutter هو العميل، وتُدمج حزم Dart/Flutter وملحقاتها الأصلية داخل APK وقت البناء؛ لا يقوم التطبيق بتنزيل مكتبات أو شيفرات تشغيل من الإنترنت.
- عنوان API الافتراضي محلي: `http://localhost:8080` على الويب والحاسوب، و`http://10.0.2.2:8080` على محاكي Android للوصول إلى الحاسوب المضيف.
- يعمل الـ API وقاعدة PostgreSQL محلياً عبر Docker Compose. لا يتطلب هذا المسار Firebase أو Supabase أو قاعدة بيانات سحابية.
- لا تضع مفاتيح أو كلمات مرور حقيقية في ملفات Git. استخدم `.env` محلياً فقط.

## تشغيل الخدمات محلياً

من جذر المستودع:

```powershell
Copy-Item .env.example .env
# عدّل .env وضع كلمات مرور ومفتاح توقيع عشوائياً خاصاً بك
docker compose up --build -d
docker compose logs -f api
```

## إنشاء ملفات منصة Android وفرض الحد الأدنى

من داخل مجلد التطبيق، أنشئ ملفات المنصة ثم اضبط الحد الأدنى على API 23:

```powershell
cd frontend/academiyat_app
flutter create --platforms=android --project-name academiyat_app --org com.academiyat .
python ../../tools/mobile/configure_android_debug_manifest.py
flutter pub get
```

يتحقق السكربت من وجود تعريف واحد لـ `minSdk`، ويضبطه على API 23، كما يضيف السماح بـ HTTP المحلي إلى بيان debug فقط. يجب تشغيله بعد `flutter create` وقبل بناء APK.

## تشغيل تطبيق Android على المحاكي

```powershell
flutter run -d android --dart-define=ACADEMIYAT_API_URL=http://10.0.2.2:8080
```

يستخدم المحاكي `10.0.2.2` للوصول إلى منفذ API المنشور على الحاسوب المضيف.

## بناء APK لجهاز Android فعلي

للاختبار المؤقت على شبكة محلية موثوقة، يمكن بناء نسخة debug مع عنوان الحاسوب المحلي:

```powershell
flutter build apk --debug --dart-define=ACADEMIYAT_API_URL=http://192.168.1.20:8080
```

استبدل العنوان بعنوان الحاسوب الفعلي. يسمح إعداد الشبكة غير المشفرة في نسخة debug فقط. لا تستخدم HTTP في نسخة release أو على شبكة عامة. لبناء release، جهّز HTTPS وشهادة موثوقة للـ API ثم نفّذ:

```powershell
flutter build apk --release --dart-define=ACADEMIYAT_API_URL=https://api.your-domain.tld
```

استبدل `api.your-domain.tld` باسم نطاق API الحقيقي القابل للوصول من أجهزة المستخدمين، مع شهادة TLS موثوقة صادرة لذلك النطاق. هذا العنوان مثال توضيحي فقط؛ لا تستخدم نطاقاً وهمياً أو عنوان `.local` في نسخة release، ولا تضع أسراراً داخل `--dart-define`. يتطلب التوزيع النهائي توقيع APK بمفتاح release خاص.

## التحقق

```powershell
cd frontend/academiyat_app
flutter test
flutter analyze
```

ملف CI يبني APK تشخيصياً للمحاكي، وليس إصداراً إنتاجياً موقعاً بمفتاح المؤسسة. يتطلب إصدار التوزيع النهائي توقيع APK بمفتاح release خاص، محفوظ خارج المستودع.