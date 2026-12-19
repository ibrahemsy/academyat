# Existing feature inventory and migration map

This inventory is based on the HTML pages currently present on `main`. It records visible page responsibilities so the Flutter migration can preserve existing workflows. It is not a claim that every workflow is complete or that backend security has been validated.

| Existing page | Current responsibility | Flutter destination |
|---|---|---|
| `index.html` | Academy home, mathematics/physics learning tracks, unit and lesson cards, quiz interactions, local progress export/import | Student home, course catalog, lesson player, offline progress |
| `account.html` | Supabase sign-up/sign-in, password reset, profile, attempts, completed lessons, certificates | Identity, profile, student dashboard |
| `admin.html` | Course and lesson CRUD, publish state, student and attempt overview | Institution admin: course and lesson management |
| `students.html` | Student list, progress, exam/lab attempts, certificates, mastery details | Institution admin: student records and reporting |
| `lesson.html` | Lesson rendering, examples, equations, quiz, lesson progress | Learning player and assessment engine |
| `preview.html` | Preview lesson content before publication | Content authoring preview |
| `exams.html` | Approved exams, free practice, attempt history and results | Exam center |
| `exam-studio.html` | Question bank and exam model authoring | Assessment authoring |
| `lesson-quiz-studio.html` | Short quizzes linked to lessons | Lesson assessment authoring |
| `assessment-analytics.html` | Question bank distribution, assessment quality and content readiness | Assessment analytics |
| `mastery.html` | Mastery progress by domain | Student mastery dashboard |
| `labs.html` | Interactive meteorology virtual laboratories and lab attempts | Interactive simulation/lab feature |
| `hierarchy.html` | Subjects, chapters, units and lesson relationships | Curriculum structure manager |
| `editor.html` | Course/lesson content authoring and media asset handling | Content studio |
| `content-review.html` | Scientific/editorial review and publication decisions | Review and approval workflow |
| `content-qa.html` | Lesson quality checks and detected issues | Content quality dashboard |
| `course-readiness.html` | Course readiness checklist/report | Course publication gate |
| `certificate-admin.html` | Issue/revoke/manage certificates | Certificate administration |
| `verify-certificate.html` | Public certificate verification | Public verification route |
| `diagnostics.html` | System/data/content readiness checks | Admin diagnostics and health checks |

## Backend references found in page code
- Tables: `academy_profiles`, `academy_courses`, `academy_chapters`, `academy_units`, `academy_lessons`, `academy_exam_attempts`, `academy_lesson_progress`, `academy_certificates`, `academy_lab_attempts`.
- Storage bucket reference: `academy-assets`.
- `account.html` and several administration pages use the Supabase JavaScript client directly in the browser.
- The live schema, constraints, RLS, Storage policies, and existing records still need verification against the actual Supabase project.

## Migration order
1. **Platform shell and design system:** navigation, localization, RTL/LTR, responsive breakpoints, secure token storage.
2. **Identity and tenant context:** central sign-in, institution picker, membership-scoped roles, tenant session switching.
3. **Student learning slice:** catalog, curriculum hierarchy, lesson player, progress synchronization and offline cache.
4. **Assessment slice:** lesson quizzes, exam attempts, question bank, mastery calculations and analytics.
5. **Institution management:** students, courses, lessons, publishing and staff permissions.
6. **Content governance:** authoring, review, QA, readiness gates and media library.
7. **Certificates and labs:** issue/verify/revoke, interactive simulations and lab reporting.
8. **Platform hardening:** Android/iOS/web/desktop builds, accessibility, secure storage, performance, backups and tenant-isolation tests.

## Migration rules
- Preserve existing routes and workflows until equivalent Flutter screens pass acceptance tests.
- Move business rules out of HTML page scripts into testable domain/services.
- Keep authorization in trusted backend/database policies; hiding a UI control is not authorization.
- All institution-owned rows and media must be associated with an institution and protected by tenant-specific authorization.
- Shared course templates and shared vocabulary/media catalogs must be separated from institution-owned student and assessment data.
- Do not copy licensed course content into the shared catalog without confirming redistribution rights.
