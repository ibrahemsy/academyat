# Educators, instructors, lecturers and university faculty

## Product decision

Academiyat is a multi-sided learning marketplace. It supports learners, individual educators, and educational organizations. A person may hold more than one professional capacity at the same time (for example, university lecturer and independent course instructor); these capacities must not require duplicate accounts.

## Educator categories

The profile supports one or more categories:

- School teacher: school subjects, grade levels, curricula, tutoring and classroom teaching.
- Professional trainer: technical, vocational, language, business and practical skills.
- University lecturer / faculty member: undergraduate and postgraduate teaching, seminars, academic supervision where authorized.
- Lecturer / guest speaker: lectures, webinars, workshops and short programs.
- Subject-matter expert: specialist courses, practical demonstrations and professional learning.
- Tutor: individual or small-group support and exam preparation.
- Institution educator: a teacher or trainer affiliated with a school, university, institute, training center or academy.

Categories describe the educator's services; authorization and permissions are granted separately and never inferred merely from a profile label.

## One identity, multiple affiliations

- A person has one platform identity and one educator profile.
- An educator may be affiliated with multiple academies and institutions.
- Each affiliation has its own role, status, permissions, start/end dates and approval record.
- A course may have one or several assigned educators, with explicit responsibilities such as lead instructor, co-instructor, teaching assistant or academic reviewer.
- An educator can also enroll as a learner; teaching and learning records remain separate.

## Educator profile

Public profile fields should include display name, biography, professional categories, subjects and specializations, languages, teaching modes (live, recorded, in-person where supported), country/time zone, availability, experience, portfolio and published courses.

Credential records should support qualification name, issuing institution, country, issue date, optional expiry, verification state, reviewer and evidence stored privately. Sensitive identity documents and certificates must never be exposed on the public profile.

Use clear verification states: unsubmitted, pending review, verified, rejected, expired, and revoked. A verified badge means only that the stated evidence was reviewed under the platform's defined process; it is not a guarantee of teaching quality or official professional licensing.

## Discovery and learner experience

Learners can discover educators by category, subject, course, language, country/time zone, teaching mode, availability, institution, qualification and learner feedback. Search results show verified status accurately and distinguish institution-affiliated educators from independent educators.

Educator pages show biography, verified qualifications (public-safe details only), teaching areas, courses, upcoming sessions, languages, teaching format and reviews. Learners can follow or contact educators through approved platform messaging, subject to privacy and safety controls.

## Teaching workspace

Educators need a workspace to:

- Create and propose courses, curricula, levels, units, lessons and assessments.
- Upload recorded lessons and learning resources under content, copyright and storage policies.
- Schedule live sessions, manage attendance and communicate with enrolled learners.
- Review submissions, grade work, provide feedback and track learner progress.
- Manage office hours, availability, enrollment requests and course announcements.
- Collaborate with co-instructors and teaching assistants using least-privilege access.
- View course analytics and their own teaching activity.

Course publication, pricing and enrollment policy remain subject to the academy's approval workflow where applicable.

## Institutions and academic governance

Institutions can invite and approve educators, verify institutional affiliation, assign educators to courses, set teaching permissions and review content. An educator's global profile must not grant access to an institution's private learners, records or course materials without an active scoped affiliation and course assignment.

University-specific features may include department/faculty, program, academic year, course code, credits, prerequisites, lecture/tutorial/lab groups, office hours and academic supervision. These fields are optional and configurable by institution; the platform must not assume one country's academic structure applies globally.

## Trust, safety and quality

- Separate qualification verification from course quality ratings and learner reviews.
- Provide report, moderation, appeal and suspension workflows.
- Protect minors with age-appropriate communication, consent and safeguarding controls.
- Keep private contact information and credential evidence access-controlled.
- Record audit events for credential review, affiliation changes, course publication, grading disputes and account restrictions.
- Prevent educators from editing or grading learners outside their assigned courses.
- Label medical, legal, financial and other regulated professional instruction with appropriate jurisdictional and qualification requirements. Do not imply that platform participation grants a professional license.

## Marketplace and compensation

Support institution-employed, contracted, volunteer and independent educators. Compensation may be salary/outside-platform, fixed course fee, per-session, revenue share or marketplace payout. Country, currency, tax, payment-provider and compliance rules are configurable. Commission and payout calculations must be transparent and tied to auditable enrollments/refunds; educator onboarding does not itself activate payouts.

## Suggested core entities

- `educator_profiles`: one-to-one with platform user.
- `educator_categories`: many-to-many professional categories.
- `educator_credentials`: private evidence metadata and verification lifecycle.
- `educator_affiliations`: institution/academy relationship and scoped role.
- `course_educators`: educator assignment and course responsibility.
- `educator_availability`: time-zone-aware availability and exceptions.
- `educator_reviews`: verified learner feedback linked to eligible learning activity.
- `teaching_sessions` and `session_attendance`: scheduled teaching and attendance.
- `educator_payout_accounts` and `educator_ledger_entries`: provider references and auditable balances, with sensitive payment data delegated to compliant providers.

All records must use stable identifiers, timestamps, status history and tenant scoping. Do not store raw card or bank credentials in Academiyat.

## Implementation status

The current API already has academy-scoped course educator assignments and membership roles. An additive PostgreSQL migration now defines educator profiles, multi-category profiles, private credential metadata and review states, academy affiliations, and explicit course assignment responsibilities. Apply `backend/Academiyat.Api/Migrations/20261206_educator_lifecycle.sql` before using these new tables, then run `verify_educator_lifecycle.sql`. The migration has been committed but has not been applied to a live database or runtime-tested in this work session. Public profile APIs, credential-review workflows, discovery, scheduling, reviews, payout processing and their authorization tests remain future implementation work.

### Educator profile review audit integrity

The super-admin educator profile review operation updates the submitted profile and inserts its `academy_audit_events` record in the same PostgreSQL transaction. If the audit insert fails, the profile status change is rolled back rather than being committed without its audit trail. The operation validates reviewer/educator identifiers and review status before opening the database connection. This protects the review transition itself; it does not replace a broader credential-verification workflow or prove that uploaded evidence has been independently authenticated.


Creator workspace activation/suspension and YouTube channel verification/rejection now follow the same transactional audit rule: each state transition and its super-admin audit event are committed together, and a failed audit insert rolls back the review. These review operations accept only their explicit pending-state transitions and validate actor/resource identifiers before database access.


### Educator affiliation review

Super-admins can review the pending academy affiliation queue through `GET /api/v1/admin/educator-affiliations/submissions` and approve or reject an individual request through `POST /api/v1/admin/educator-affiliations/{affiliationId}/review`. Approval activates the affiliation; rejection records a rejected state. The affiliation transition and its academy-scoped audit event are committed in one PostgreSQL transaction. The queue is bounded to the oldest 500 pending requests. This API foundation does not itself grant academy membership or course access; those permissions remain governed by the existing membership and assignment policies.


Educator affiliation requests are also atomic: creating the pending affiliation and writing its academy-scoped audit event occur in one transaction. A duplicate user/academy/role request is returned as a conflict-style domain error, and a failed audit insert cannot leave an unaudited pending affiliation.


The pending affiliation moderation queue distinguishes an actually empty queue from an unavailable database. Storage connection and command failures are logged and returned as a service-unavailable result rather than being presented to administrators as “no pending requests”.


### Educator self-service affiliations

Authenticated educators can review their own academy affiliation history through `GET /api/v1/educator/affiliations` and submit a new request through `POST /api/v1/educator/affiliations`. The Flutter self-service page reads the public academy catalogue, lets the educator choose an academy and teaching role, and shows pending, active, rejected, suspended, or ended states. The API derives the educator identity from the authenticated principal; clients cannot submit an affiliation for another user. Database failures are surfaced as service-unavailable responses rather than empty histories.


Educators may withdraw only their own pending affiliation request using `DELETE /api/v1/educator/affiliations/{id}`. The transition to `withdrawn` and the corresponding audit event are committed in one transaction. Active, rejected, suspended, ended, or another educator's requests cannot be withdrawn through this endpoint.


The super-admin affiliation queue includes educator display names and localized academy names through read-only joins to the educator profile and academy directory. It continues to expose the educator's user ID for unambiguous review while avoiding a separate lookup round trip per request.


## Educator affiliation lifecycle management

The super-admin affiliation management screen lists approved active and suspended educator affiliations with localized educator/academy context. Super-admins can suspend an active affiliation, reactivate a suspended affiliation, or end either state. Ended affiliations are terminal and are not returned to the managed queue. The API enforces the transition rules in the database update itself and writes the state change plus its `academy_audit_events` record in one PostgreSQL transaction. The API is exposed at:

- `GET /api/v1/admin/educator-affiliations/managed`
- `PATCH /api/v1/admin/educator-affiliations/{affiliationId}/status` with `active`, `suspended`, or `ended`

These endpoints require the `SuperAdmin` policy. The existing educator self-service withdrawal and pending-review workflow remains separate.


### Affiliation management search and pagination

The super-admin managed-affiliations endpoint accepts `search`, `status`, `page`, and `pageSize` query parameters. Search covers educator display name, academy identifier and localized academy names, and educator user ID. Status can be `all`, `active`, or `suspended`; page size is bounded to 100 and search input to 120 characters. The response is an envelope containing `items`, `totalCount`, `page`, `pageSize`, `status`, and `search`. The Flutter screen exposes these filters and page navigation so administrators do not have to load an unbounded affiliation list.


### Linking approved educator affiliations to academy teaching permissions

An active affiliation is not by itself a course permission. A super-admin can explicitly provision an active educator affiliation into an active `academy_memberships` instructor membership through `POST /api/v1/admin/educator-affiliations/{affiliationId}/provision`. Only teaching roles (`teacher`, `trainer`, `lecturer`, `teaching_assistant`) are eligible. Provisioning is transactional with its audit event and checks that the educator account and academy are active and that the affiliation is within its optional start/end dates. Existing memberships with another role, or instructor memberships that are pending/suspended/revoked, are never overwritten or silently reactivated.

For educator-linked instructor memberships, course assignment, assigned-course listings, instructor authorization, and private media access additionally require an active educator affiliation within its validity dates. Suspending or ending the affiliation therefore removes instructor access without deleting assignments or rewriting a separate academy membership. Reactivating the affiliation restores access only when the instructor membership itself remains active. Legacy instructor memberships without an educator affiliation continue to use the existing academy-membership rules.


### Course instructor responsibilities

Course instructor assignments now carry an explicit responsibility: `lead_instructor`, `co_instructor`, or `teaching_assistant`. The academy administrator can set or change the responsibility from the course editor. For educators with an approved affiliation, the requested responsibility must match the affiliation role: teaching assistants can only be assigned as teaching assistants, while teachers, trainers, and lecturers can be lead or co-instructors. Legacy instructor memberships without educator affiliations retain the existing assignment behavior. Changing an existing assignment's responsibility updates the same assignment row rather than creating a duplicate. Assignment creation, responsibility changes, and unassignment are committed together with their audit events in PostgreSQL transactions. Instructor authorization, assigned-course lists, instructor roster visibility, media operations, learner progress, and assessment-attempt reads all enforce the same role-to-responsibility compatibility rule.


### Atomic review, assessment, and lesson-progress auditing

Creator-course review now commits the course status, its levels and embedded assessment publication state, and the reviewer audit event in one PostgreSQL transaction. A review cannot publish a course without its audit record, or leave an audit record for a review whose database changes rolled back.

Learner assessment attempts are inserted together with their audit event in one transaction. The audit metadata captures course, assessment, assessment version, and pass result; the answer payload remains in the private attempt record. Lesson completion similarly commits progress and its audit event together. Repeating completion for the same lesson content version is idempotent and does not generate another audit event; a changed lesson content version is recorded as a new completion event. These operations continue to fail closed when the database is unavailable.

Assessment submission also validates the exact enrollment identifier together with learner identity, course, active enrollment status, and the currently published assessment version before storing an attempt. A different active enrollment for the same course cannot be used to satisfy a request carrying another enrollment ID.


### Atomic creator authoring history

Course creation and updates, level creation and updates, assessment creation, submission for review, and market-specific price changes now persist their audit events in the same PostgreSQL transaction as the underlying mutation. The endpoint layer no longer performs a second, separate audit write for these actions. This keeps the audit trail consistent with the committed course content and pricing state: either both the business change and its audit event commit, or neither does.


### Atomic creator playlist lifecycle

Creator playlist creation, adding a video, reordering items, submitting a playlist for review, and administrator approval/suspension now commit their audit event with the associated database mutation in one PostgreSQL transaction. Reordering to the already persisted order is an idempotent no-op. The reviewer identity is passed into the store so the audit actor is the actual administrator performing the decision.


### Atomic creator referral lifecycle

Referral-code creation, activation/pause/revocation, and learner first-touch attribution now persist their audit events within the same PostgreSQL transaction as the referral state change. The first-touch conflict remains idempotent: an existing attribution is returned without a duplicate audit record. Random referral-code collisions are handled with conflict-safe inserts so retrying does not poison the surrounding transaction.


### Atomic educator and creator onboarding

Educator profile upsert and submission, credential creation, creator workspace creation, and YouTube channel linking now persist their audit events within the same PostgreSQL transaction as the underlying mutation. Audit metadata is deliberately minimized: profile updates record status and category count, credential events record only the credential type, and channel events record the external channel identifier—not private evidence or biography content. The endpoint layer no longer performs separate audit writes after these mutations.


### Idempotent educator profile submission

Profile submission is retry-safe: once a profile reaches `submitted`, repeated or concurrent submission requests return success without creating duplicate audit events. Missing profiles and other invalid lifecycle states remain rejected.


### Educator profile input validation

Educator profile upsert validates the actor identifier and required option collections before opening a database connection. Null biography text is normalized safely; oversized biography and invalid profile options are rejected with client-correctable errors distinct from database outages.
