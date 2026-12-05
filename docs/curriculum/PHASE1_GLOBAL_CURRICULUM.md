# المرحلة 1 — المنهج العالمي الموحد (Academiyat)

**الفرع:** `feature/phase1-global-curriculum`  
**لا يمس:** خدمات Backend ولا واجهات Flutter  
**تنسيق الاستيراد:** يستخدم `content/schemas/legacy-imported-course.schema.json` للوثائق المتداخلة المستوردة. يبقى `content/schemas/course.schema.json` العقد التشغيلي المعتمد للمنصة (وثيقة دورة منفصلة ومراجع مستويات). لا تستبدل أحد النموذجين بالآخر دون محول بيانات واختبارات توافق.

## الأهداف المنفذة في هذه الدفعة

1. **جرد المصادر** من `flutter-programming-academy` (68 مقرراً، 340 مستوى، 2315 درساً) ومن `spa-academy` (مسارات إنجليزية).
2. **تصنيف عالمي** في `content/taxonomy/global-specializations.json`.
3. **هيكل موحد:** تخصص ← مقرر ← مستوى ← وحدة/دروس ← نشاط/تقييم.
4. **بيانات وصفية موحدة** عبر `content/schemas/lesson-metadata.schema.json`.
5. **آلية تحقق اكتمال** `content/curriculum/scripts/curriculum_audit.py` وتقارير تحت `content/reports/phase1/`.
6. **إثراء أصلي** لمستوى أساسيات بايثون ووحدة تأسيسية في محاسبة 1 وعينة إنجليزي A1.
7. **حفظ المصدر والحقوق:** كل المستورد يبقى `draft`.
8. **ملاحظات تكرار:** النسخ الأقدم من الاستيراد لا تُعامل كفهرس حي.
9. **مراجعة بنيوية:** توجد مراجع تخصص في مراحل التعليم لم تُطابق بعد عقدة في التصنيف العالمي؛ راجع `content/reports/phase1/taxonomy-reference-gaps.md` قبل النشر.

## تشغيل تدقيق الاكتمال

```bash
export CURRICULUM_ROOT=content/catalog/imported/develop-unified-curriculum
export REPORTS_DIR=content/reports/phase1
python3 content/curriculum/scripts/curriculum_audit.py
```

## سياسة المحتوى

- لا نسخ لمحتوى محمي دون ترخيص واضح.
- المحتوى الأصلي المضاف في هذه المرحلة حقوقه لأكاديميات.
- الاختبارات والأسئلة المرفقة مع الإثراء أصلية لأغراض تعليمية.
