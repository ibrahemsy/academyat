# Instructor learner progress

## Endpoint

`GET /api/v1/instructor/academies/{academyId}/courses/{courseId}/learners`

The endpoint is available to authenticated instructors who have an active instructor membership and an active assignment to the exact academy/course pair. A user cannot enumerate learners in another instructor's course by changing route parameters. The API checks the assignment in the identity database before returning any learner data.

## Response fields

Each item represents one active or completed enrollment:

- `enrollmentId`, `studentId`, and `email`: enrollment and student references.
- `enrollmentStatus`: current enrollment state.
- `enrolledAt`: enrollment timestamp.
- `trackedLessons`: number of lesson-progress records for this enrollment.
- `completedLessons`: number of those records in the completed state.
- `averageProgressPercent`: average progress across tracked lessons (not an estimate of untracked lessons).
- `lastActivityAt`: latest lesson-progress update, or null if the student has not started.
- `assessmentAttempts`: submitted attempts with a recorded score.
- `averageAssessmentScore`: average score for those attempts, or null when no scored attempt exists.
- `hasIssuedCertificate`: true only when an issued certificate exists for the enrollment.

The query excludes inactive users, suspended/revoked student memberships, and cancelled/expired/pending enrollments. It uses separate progress and assessment aggregates to avoid multiplying lesson counts by assessment-attempt joins.

## Flutter experience

The assigned instructor sees a course-specific learner panel with a roster, completion and certificate totals, per-student progress bars, completed lesson counts, scored assessment attempts, and last activity. The panel offers retry when the API cannot be reached. It is not shown to ordinary students or to instructors who are not assigned to the course.

## Operational note

The endpoint reads from the configured PostgreSQL identity database. It does not expose assessment answers, private review notes, or certificate personal data. Database-backed authorization and aggregation still need verification against a provisioned PostgreSQL test instance before production rollout.
