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
- Repeating an existing course-instructor assignment is an idempotent success: it preserves the original assignment timestamp and actor, returns `status: already_assigned`, and does not create a duplicate `course.instructor_assigned` audit event. Inactive or non-member accounts still fail the active-instructor membership requirement. The course-level instructor list, assignment, and unassignment endpoints return HTTP 503 for PostgreSQL or timeout failures rather than exposing database exceptions as generic server errors. Repeating an unassignment is also a successful no-op (`status: already_unassigned`) and does not create another audit event.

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

## قوائم التعلم لصناع محتوى YouTube

تدعم المرحلة الحالية إضافة روابط قوائم YouTube يدوياً، وإدراج روابط الفيديو وترتيبها داخل قائمة يملكها المدرّس. لا يتم تنزيل الفيديو أو إعادة استضافته، ولا يُدّعى امتلاك المحتوى.

- `POST /api/v1/creator/playlists` — إنشاء قائمة مرتبطة بمساحة المنشئ؛ تبدأ كمسودة.
- `GET /api/v1/creator/playlists` — قوائم المنشئ.
- `POST /api/v1/creator/playlists/{playlistId}/items` — إضافة فيديو YouTube يدوياً.
- `GET /api/v1/creator/playlists/{playlistId}/items` — عرض عناصر القائمة لصاحبها.
- `PUT /api/v1/creator/playlists/{playlistId}/items/order` — إعادة ترتيب جميع العناصر.
- `POST /api/v1/creator/playlists/{playlistId}/submit` — إرسال قائمة غير فارغة للمراجعة بعد تفعيل مساحة المنشئ.
- `GET /api/v1/creator/{slug}/playlists/{playlistId}` — عرض قائمة منشورة فقط.
- `GET /api/v1/admin/creator-playlists/submissions` و`POST /api/v1/admin/creator-playlists/{playlistId}/review` — مراجعة القوائم ونشرها أو تعليقها بواسطة SuperAdmin.

تُحفظ القوائم اليدوية بحالة ملكية `unverified` حتى إجراء تحقق مستقل. الترتيب محدود بـ500 فيديو لكل قائمة. لا يوجد بعد ربط OAuth أو استيراد YouTube Data API أو التحقق الآلي من ملكية القناة/القائمة، ولا يُسمح باعتبار المشاهدات أو إيرادات YouTube إيراداً للمنصة.

## سجل التدقيق الإداري

- `GET /api/v1/admin/audit-events?page=1&pageSize=50` — قراءة سجل التدقيق بترتيب الأحدث أولاً، مع حد أقصى 100 حدث في الصفحة وإرجاع العدد الإجمالي. يدعم `academyId` و`action` و`resourceType` كمرشحات اختيارية؛ يقتصر طول نوع العملية على 100 محرف ونوع المورد على 80 محرفاً.
- يمكن لـSuperAdmin ترك `academyId` فارغاً لعرض أحداث جميع الأكاديميات، أو تحديد أكاديمية بعينها. يمكنه أيضاً تصفية الأحداث بواسطة `action`.
- يمكن لمدير الأكاديمية قراءة سجل أكاديميته فقط، ويجب تمرير `academyId` والتحقق من عضوية `academy_admin` الفعالة. لا يستطيع مدير أكاديمية الاطلاع على سجل أكاديمية أخرى.
- تتضمن الاستجابة هوية المنفذ وبريده عند توفرهما، ونوع المورد ومعرّفه والبيانات الوصفية ووقت الحدث. لا يُتاح هذا المسار للطلاب أو المدرسين.
- الاستعلام يستخدم ترقيم صفحات وفهارس زمنية، ولا يعيد كامل سجل التدقيق دفعة واحدة. واجهة عرض سجل التدقيق داخل Flutter ما زالت مطلوبة.

## جداول PostgreSQL

تُنشأ البنية الأولى تلقائياً وبشكل idempotent عند بدء API:
- `academy_users`, `academies`, `academy_memberships`
- `academy_course_instructors`, `academy_media_assets`
- `course_enrollments`, `lesson_progress`, `assessment_attempts`
- `academy_audit_events`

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

## حدود الإصدار الحالي

تخزين الوسائط الحالي محلي على خادم واحد؛ يلزم نقله إلى object storage/CDN مشترك قبل التوسع الأفقي، وإضافة فحص ملفات ضارة وتحويل الفيديو وحصص التخزين. ملفات PDF تفتح حالياً في عارض خارجي دون علامة مائية، ولا يمكن ضمان منع حفظها أو تصوير الشاشة. لا توجد بعد خدمة إرسال تحقق البريد، استعادة كلمة المرور، تدوير وإبطال refresh tokens، تكامل Google Meet الفعلي، المدفوعات والعمولات، واجهة سجل التدقيق، النسخ الاحتياطي واختبارات الحمل.

تحرير JSON يستخدم أقفالاً داخل عملية API واحدة ومجلد ملفات محلياً. لا تشغّل عدة نسخ API ككتّاب للمحتوى قبل نقل الوثائق إلى تخزين مشترك ذي إصدارات وقفل موزع. هذه واجهات تطوير تحتاج اختبارات بناء وتشغيل فعلية قبل اعتبارها جاهزة للإنتاج.

## فحوصات صحة الخدمة

- `GET /health/live` — فحص حيوية عملية API؛ لا يعتمد على قاعدة البيانات.
- `GET /api/v1/health/ready` — فحص الجاهزية الفعلية عبر فتح اتصال PostgreSQL وتنفيذ `SELECT 1`. يعيد HTTP 200 فقط عند نجاح الفحص، وHTTP 503 عندما تكون قاعدة البيانات غير مهيأة أو غير قابلة للوصول.
- لا يُعدّ وجود Connection String وحده دليلاً على جاهزية الخدمة؛ يجب نجاح الاتصال والاستعلام. تُحترم مهلة الإلغاء أثناء الفحص.


### Administrative audit time windows
- `GET /api/v1/admin/audit-events` accepts optional ISO-8601 `createdFrom` and `createdTo` timestamps. The lower bound is inclusive and the upper bound is exclusive, both applied consistently to the page query and total count.
- A supplied range must be increasing and no longer than 366 days. Requests outside these bounds are rejected before database access.


- The administrative audit feed supports an optional case-insensitive exact actor-email filter (`actorEmail`), applied consistently to result rows and total count.


- Successful password-based sign-ins emit an `account.login_succeeded` audit event for the authenticated account. Failed sign-ins are not written as user-attributed events because no authenticated actor is established.


### Administrative audit CSV export
- `GET /api/v1/admin/audit-events/export` exports the audit feed using the same academy, action, resource-type, actor-email, and creation-time filters as the JSON endpoint.
- Export access follows the same authorization rule: super administrators can export the global feed; academy administrators must specify an academy in which they hold the administrator role.
- Exports are capped at 5,000 matching rows. Narrow filters when the cap is exceeded. CSV fields are quoted and embedded quotes escaped; output is UTF-8 with BOM for spreadsheet compatibility.


### Refresh-token lifecycle
- Successful registration and password login issue a 30-minute JWT access token and a cryptographically random refresh token valid for 30 days.
- Refresh tokens are stored only as SHA-256 hashes in `academy_refresh_tokens`; the raw value is returned once to the client.
- `POST /api/v1/auth/refresh` rotates a refresh token atomically and returns a replacement access/refresh pair. A consumed token cannot be used again.
- `POST /api/v1/auth/logout` revokes the presented refresh token for the authenticated account.
- A successful password change revokes all existing refresh tokens and issues one replacement for the current client.
- Refresh-token revocation prevents future access-token renewal. Already-issued JWT access tokens remain valid until their 30-minute expiry; immediate JWT revocation is not yet implemented.


### Account session management
- `GET /api/v1/auth/sessions` lists the authenticated user's unexpired, non-revoked refresh-token sessions.
- `DELETE /api/v1/auth/sessions/{sessionId}` revokes one session owned by the authenticated user.
- `POST /api/v1/auth/sessions/revoke-others` requires the current active refresh token and revokes every other active refresh session for that account.
- Session changes are recorded in the administrative audit feed. Revoking a refresh session prevents future renewal; its already-issued access JWT remains valid until its normal expiry.

- `GET /api/v1/auth/sessions` lists active refresh sessions for the authenticated account.
- `DELETE /api/v1/auth/sessions/{sessionId}` revokes one session belonging to that account.
- `POST /api/v1/auth/sessions/revoke-others` validates the caller's current refresh token and revokes every other active refresh session in one transaction.


### Immediate access-token revocation
- Each JWT `jti` is stored as `access_token_id` on its active refresh-session row.
- JWT bearer validation checks that the user/session/token ID still exists as an unexpired, non-revoked session in PostgreSQL. Logging out, revoking a device session, ending other sessions, or changing the password therefore invalidates the corresponding access JWTs on subsequent requests instead of waiting for the 30-minute JWT expiry.
- This check is fail-closed: protected requests require the identity database to be reachable. It adds one indexed session lookup to bearer-token validation.
- Existing refresh sessions created before the `access_token_id` column was introduced have no bound access JWT. Their refresh token can still be rotated into a bound session; clients without a refresh token must sign in again.


- Refresh-token replay detection: if a previously consumed refresh token is presented again, the API treats it as possible token theft/concurrent replay, revokes the affected device's refresh-token family while leaving other device sessions intact, and records `account.refresh_token_reuse_detected` without logging the token value.


### Email verification and account recovery
- Configure `Email:ProviderUrl` as an HTTPS endpoint accepting a bearer-authenticated JSON POST with `from`, `to`, `subject`, `text`, and `html`; configure `Email:ApiKey` and `Email:From`.
- Set `Auth:RequireEmailConfirmation=true` to require verification before login. When enabled, registration returns HTTP 202 and withholds access/refresh tokens until the email is confirmed.
- `POST /api/v1/auth/email-verification/request` sends a generic confirmation response; `POST /api/v1/auth/email-verification/confirm` consumes a one-time code.
- `POST /api/v1/auth/password/forgot` sends a generic response to avoid disclosing whether an email is registered; `POST /api/v1/auth/password/reset` accepts the one-time code and a new password.
- Verification codes are stored only as SHA-256 hashes, expire after 24 hours (verification) or 30 minutes (password reset), and are single-use. Issuing a new code invalidates earlier outstanding codes for that purpose.
- Password reset enforces the 12–256 character password policy, clears login lockout counters, and revokes every active refresh session. Email delivery is disabled unless all three provider settings are configured.


### Administrative marketplace transaction ledger
- `GET /api/v1/admin/billing/transactions` is restricted to `super_admin` and returns a newest-first, paginated view of marketplace payment transactions with learner email, creator workspace ID, provider reference, gross amount, refunded amount, currency, status, and timestamps.
- Optional filters: `status`, `currencyCode`, `createdFrom` (inclusive), and `createdTo` (exclusive). Date windows must be ordered and no longer than 366 days. Page size is limited to 100.
- The endpoint exposes transaction metadata only through the transaction's existing API response contract; the Flutter admin ledger deliberately avoids rendering raw metadata or payment credentials.
- This ledger is operational visibility for the existing sandbox payment flow; it does not enable live card processing or real payouts.


### Payment webhook request limits
- The sandbox webhook endpoint rejects request bodies larger than 64 KiB with HTTP 413 before attempting signature processing.
- The limit is enforced while streaming the body, including requests without a declared Content-Length, and malformed UTF-8 payloads are rejected. This bounds memory consumption before the provider-specific signature and event validation run.


### Refund safety boundary
- Ledger-only refunds are accepted only for the deterministic `sandbox` provider.
- Refund attempts for any other provider return HTTP 409 (`provider_refund_not_supported`) and leave the payment ledger unchanged.
- A live-provider refund must first be implemented as a provider-side operation with idempotency and verified provider outcome; only then may the corresponding ledger and commission entries be updated.


### Creator payout safety boundary
- Admins may review, approve, reject, or move a payout request into processing, but cannot mark it `paid` through a manually supplied reference.
- The API returns HTTP 409 (`provider_payout_not_supported`) for a paid transition until a payout-provider adapter confirms an actual transfer.
- Creator commission entries are not marked paid by an administrative status edit. A future provider integration must verify the transfer and reconcile the exact payout allocation before changing ledger entries.

### Provider transaction replay protection
- Captured-payment persistence serializes claims for the same provider key and provider transaction ID using a transaction-scoped PostgreSQL advisory lock.
- If a provider transaction ID is already attached to a payment, a webhook using a different platform idempotency key is rejected with `provider_transaction_reused`; it cannot create a second transaction or commission entry.
- This is a server-side ledger replay guard, not a replacement for provider event-signature verification, provider-side idempotency, or a dedicated unique database constraint in a future migration.

### Administrative billing reconciliation
- `GET /api/v1/admin/billing/reconciliation?limit=100` is restricted to `super_admin` and runs read-only checks across payment transactions and creator commission entries.
- It counts captured/partially-refunded/refunded transactions without a commission entry, commission entries without a payment transaction, duplicate provider transaction references, duplicate commission entries per transaction, commission splits whose creator/platform amounts do not reconcile to gross, and refunds exceeding gross amounts.
- The response includes up to 500 recent issue samples and a `truncated` flag. Amounts are reported in their original currency's minor units; do not aggregate different currencies without conversion.
- This is an internal-ledger consistency report. It does not contact payment providers or prove settlement, chargeback, bank-transfer, or payout completion.


### Payout review UI safety
- The Flutter SuperAdmin payout queue does not offer a manual `paid` action while no verified payout-provider adapter exists. It communicates that a manually entered reference is not proof of settlement.
- Admins can still review, approve, reject, cancel eligible requests, and mark an in-progress transfer as failed. The backend independently rejects `paid` transitions until provider confirmation is implemented.


### Payout audit context
- Creator payout request audit events include the creator workspace, amount in its original currency minor units, payout provider key, and initial status.
- Super-admin payout review events include the resulting status and the same financial context, plus a boolean indicating whether a provider payout reference was supplied.
- Payout destination details and provider credentials are deliberately excluded from audit metadata. These events appear in the existing protected administrative audit history.


### Creator payout cancellation
- An authenticated creator can cancel only their own payout requests while the request is `requested`, `under_review`, or `approved`.
- Ownership and cancellable status are enforced together in the database update; missing, foreign, and non-cancellable requests return the same conflict response.
- Cancellation is recorded in the administrative audit history. The request is retained as `cancelled` rather than deleted, and its amount is no longer counted among active payout reservations.
- Requests already in `processing` cannot be cancelled by the creator because a transfer may already be underway.


### Creator spendable earnings balance
- The creator earnings balance endpoint reports spendable earnings, not the gross sum of available commission entries.
- Active payout requests in `requested`, `under_review`, `approved`, and `processing` are subtracted from available commission earnings, matching the reservation rules used when a new payout request is created.
- Cancelled, rejected, and failed payout requests are not counted as active reservations.
- Aggregation uses PostgreSQL `numeric` to avoid overflowing while summing ledger entries and reservations, then clamps the displayed result to the non-negative `bigint` range.
- The Flutter creator earnings screen labels this as the withdrawable balance and explains that it is not evidence of an external transfer.


### Creator earnings statement breakdown
- The authenticated creator earnings balance response includes separate totals for commission entries in `pending`, `held`, `available`, and `reversed` states, plus active payout reservations and payout requests recorded as `paid`.
- `spendableMinor` is calculated only from available commission entries less active payout reservations; pending and held earnings are not treated as immediately withdrawable.
- Each total is scoped to the authenticated creator workspace and one normalized currency. No amounts from different currencies are combined.
- Aggregate totals use PostgreSQL `numeric` and are clamped to the non-negative `bigint` range before serialization.
- The Flutter earnings page presents the breakdown alongside the withdrawable balance so creators can distinguish unsettled, held, reserved, reversed, and paid-status amounts.


### Creator statement CSV export
- The Flutter creator earnings page can copy a CSV statement containing the currently loaded earnings ledger entries and payout requests.
- The export uses separate `earning` and `payout` record types, preserves original currency codes and minor-unit amounts, and includes status and creation time.
- The UI explicitly labels the export as the loaded data; it does not imply that the first 50 records represent the creator's complete historical statement.
- CSV fields are quoted and embedded quotes are escaped; a UTF-8 BOM is included for spreadsheet compatibility.


### Creator earnings ledger pagination and date filters
- `GET /api/v1/creator/earnings/ledger` returns a paginated object containing `items`, `totalCount`, `page`, and `pageSize`, rather than an unbounded list.
- The query is always scoped to the authenticated creator workspace and a single normalized currency; it supports stable newest-first ordering by creation timestamp and ID.
- Optional `createdFrom` is inclusive and `createdTo` is exclusive. When both are supplied, the range must be ordered and no longer than 366 days.
- Page size is restricted to 1..100 and the default is 25. Offset calculation uses a 64-bit integer.
- The Flutter creator statement screen provides date filtering and previous/older page navigation. Its CSV action exports only the currently loaded ledger page plus the currently loaded payout request list, and labels that scope explicitly.


### Creator payout history pagination
- `GET /api/v1/creator/payouts` returns `items`, `totalCount`, `page`, and `pageSize`; it is scoped to the authenticated creator workspace and ordered newest-first by timestamp and ID.
- Page size is restricted to 1..100 and defaults to 25. Offset arithmetic uses a 64-bit integer.
- The Flutter creator earnings page provides independent previous/older navigation for payout requests as well as the commission ledger.
- The statement CSV export includes the payout request rows currently loaded in the UI, not an unbounded export of every historical payout page.


### Creator history database failure responses
- The paginated creator earnings ledger and payout history endpoints map PostgreSQL connection exceptions and command timeouts to HTTP 503 responses.
- This avoids returning an unhandled server error for a temporary billing database outage and keeps the client-facing failure contract consistent with the explicit `database_unavailable` store result.


### Academy member directory
- `GET /api/v1/admin/academies/{academyId}/members` returns a paginated object with `items`, `totalCount`, `page`, and `pageSize`; the default page size is 25 and the maximum is 100.
- Optional `search` matches email addresses case-insensitively. Wildcard characters supplied by users are escaped and treated literally.
- Optional `role` and `status` filters narrow the academy membership list; supported roles are `student`, `instructor`, and `academy_admin`, while supported statuses are `pending`, `active`, `suspended`, and `revoked`.
- Access remains restricted to an authenticated academy administrator for the requested academy. Count and page queries share the same academy and filter predicates. Repeating an update with the same role and status is an idempotent no-op (`result: already_current`) and does not create a duplicate membership audit event.
- The Flutter academy management screen includes email search, role/status filters, total result count, and previous/next page navigation.
- Invalid role/status filters and pagination values are rejected before database access. Membership activation, suspension, role changes, and audit persistence map PostgreSQL connection failures and command timeouts to HTTP 503 rather than leaking an unhandled server error. The Flutter workspace distinguishes a real change from a repeated no-op update.


### Academy member directory CSV export
- `GET /api/v1/admin/academies/{academyId}/members/export` applies the same email, role, and status filters as the member directory and exports the matching rows in UTF-8 CSV with a BOM.
- The export is restricted to the same academy-administrator authorization check as the directory. It returns at most 10,000 rows to bound memory and response size.
- Response headers `X-Export-Truncated` and `X-Export-Limit` disclose whether the result was capped; narrow the filters when a larger academy must be exported in batches.
- CSV cells are quoted and escaped, and formula-leading values are neutralized for safer spreadsheet opening.
- The Flutter academy management screen copies the full filtered CSV export to the clipboard and reports when the 10,000-row cap was reached.


### Academy instructor assignment overview
- `GET /api/v1/admin/academies/{academyId}/instructors/assignments` returns the academy's instructor roster with membership status, join date, assigned course IDs, and assignment count.
- The query is scoped to the requested academy and active user accounts, and includes pending, active, suspended, and revoked instructor memberships so administrators can review the roster lifecycle.
- Assignment records are reported even for suspended or revoked memberships; those assignments do not grant access while the membership is inactive. Reactivating an eligible instructor membership restores the existing course assignments without requiring duplicate assignment records.
- Access is restricted to an authenticated administrator of the same academy. Database connectivity failures and command timeouts return HTTP 503.


### Educator affiliation provisioning
- Super-admins can explicitly provision an active educator affiliation into an active instructor academy membership using `POST /api/v1/admin/educator-affiliations/{affiliationId}/provision`.
- Provisioning is limited to teaching roles and commits the membership plus the academy audit event in one transaction.
- Existing memberships are not overwritten: another role returns a conflict, and an inactive instructor membership is not silently reactivated.
- For accounts that have an educator affiliation, instructor course assignment and access require that affiliation to remain active. Suspension/ending blocks access while preserving assignment records; reactivation restores access only if the instructor membership is still active.

- Provisioning and instructor access also enforce optional affiliation start/end timestamps; an active status outside its validity window does not grant course or private-media access.


### Course instructor responsibilities
- Course instructor assignments store a responsibility of `lead_instructor`, `co_instructor`, or `teaching_assistant`.
- The course editor can assign or change the responsibility. Existing assignment rows are updated in place when the responsibility changes.
- Educator affiliation roles constrain the responsibility: `teaching_assistant` maps only to the assistant responsibility; `teacher`, `trainer`, and `lecturer` map to lead/co-instructor. A mismatch is rejected.

- Assignment creation and responsibility changes are committed atomically with their academy audit event; repeating an unchanged assignment is an idempotent no-op without a duplicate audit entry.

- The same educator-role/responsibility compatibility check is enforced on instructor authorization, course lists, private media operations, learner progress, and assessment-attempt reads—not only when an assignment is written.

- Instructor unassignment is also transactional with its audit record and captures the previous responsibility; a repeated unassignment is an idempotent no-op without a duplicate audit event.


### Learning workflow audit consistency
- Creator-course review, including level/assessment publication changes, is atomic with its reviewer audit event.
- Learner assessment attempt creation is atomic with an audit event that records course, assessment, version, and pass status without duplicating the private answers.
- Lesson completion and its audit event are atomic. Repeated completion of the same content version is a no-op; a new content version creates a new completion event.
- These mutations fail closed when PostgreSQL is unavailable.


### Creator authoring audit consistency
- Creating and editing a creator course now commits the course row and its audit event in one PostgreSQL transaction.
- Creating and editing course levels, creating assessments, submitting a course for review, and setting a market-specific course price also commit their audit event in the same transaction as the corresponding data mutation.
- The API no longer writes a second endpoint-level audit record for these operations; audit failure rolls back the associated mutation instead of leaving an untracked change.


### Creator playlist audit consistency
- Playlist creation, item addition, item reordering, submission for review, and administrator review now persist their audit events in the same PostgreSQL transaction as the playlist mutation.
- Reordering to the existing item order is an idempotent no-op and does not create another audit event.
- Endpoint-level duplicate audit writes were removed; audit persistence failures roll back the associated playlist change.


### Creator referral audit consistency
- Referral-code creation, status changes, and first-touch attribution now commit their audit events in the same PostgreSQL transaction as the referral mutation.
- A repeated first-touch attribution remains an idempotent response and does not create a second attribution or audit event.
- Referral-code collision retries use conflict-safe inserts so a random collision does not leave the transaction aborted.


### Educator and creator onboarding audit consistency
- Educator profile upsert, profile submission, credential creation, creator workspace creation, and YouTube channel linking now commit their audit events in the same PostgreSQL transaction as the corresponding write.
- Audit metadata excludes educator biography, credential evidence keys, and other private content.
- Endpoint-level duplicate audit writes were removed so the API acknowledges only fully audited changes.


### Idempotent educator profile submission
- Repeating or concurrently retrying submission for a profile already in the `submitted` state returns the same successful outcome without adding a second audit event.
- Missing profiles and profiles in any other non-draft state retain the existing invalid-state response.


### Educator profile input validation
- Educator profile upsert rejects an empty user identifier and null option collections before database access.
- A null biography is normalized to an empty string, and oversized biographies remain rejected.
- Invalid input is distinguished from database unavailability so clients can correct requests instead of retrying them as infrastructure failures.


### Creator workspace input validation
- Creator workspace reads reject empty user/workspace identifiers before opening PostgreSQL connections. Public slug lookups accept only the same normalized slug format used during workspace creation.
- Creator workspace status changes reject empty workspace/actor identifiers and unsupported statuses before database access. Channel listing and workspace ownership checks also fail closed for empty identifiers.


### Creator workspace status audit integrity
- Creator workspace status changes lock the target row, verify ownership/administrator authority, update the status, and write the audit event in one PostgreSQL transaction.
- Audit metadata records the previous and requested status plus whether the actor used super-administrator authority; it excludes private profile content.
- Repeating the current status is an idempotent no-op and does not create duplicate audit events. An audit failure rolls back the status change.


### Idempotent creator workspace review
- Administrator review locks the workspace row before reading its current state and applying a decision.
- Retrying the same approval/suspension decision returns success without another audit event.
- A conflicting decision or a workspace that is no longer pending review is rejected; the state update and review audit remain in one transaction.
