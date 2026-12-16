-- Supporting indexes for institution-scoped academic reporting.
-- Partial indexes keep the reporting path small as historical cancelled rows grow.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_course_enrollments_academy_course_status
    ON public.course_enrollments(academy_id, course_id, status)
    INCLUDE (user_id, enrolled_at)
    WHERE status IN ('active', 'completed');

CREATE INDEX IF NOT EXISTS ix_course_enrollments_academy_enrolled_at
    ON public.course_enrollments(academy_id, enrolled_at DESC)
    INCLUDE (course_id, user_id)
    WHERE status IN ('active', 'completed');

COMMIT;
