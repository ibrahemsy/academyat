-- Ensure a settled order item can only unlock the matching learner/course enrollment.
BEGIN;

CREATE OR REPLACE FUNCTION enforce_course_enrollment_payment_link_scope()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    order_academy_id text;
    order_learner_id uuid;
    item_course_id text;
    enrollment_academy_id text;
    enrollment_course_id text;
    enrollment_user_id uuid;
BEGIN
    SELECT o.academy_id, o.learner_user_id, i.course_id
      INTO order_academy_id, order_learner_id, item_course_id
      FROM marketplace_course_order_items i
      JOIN marketplace_course_orders o ON o.id = i.order_id
     WHERE i.id = NEW.order_item_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course order item for enrollment payment link does not exist'
            USING ERRCODE = '23503';
    END IF;

    SELECT academy_id, course_id, user_id
      INTO enrollment_academy_id, enrollment_course_id, enrollment_user_id
      FROM course_enrollments
     WHERE id = NEW.enrollment_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course enrollment for payment link does not exist'
            USING ERRCODE = '23503';
    END IF;

    IF order_academy_id <> enrollment_academy_id
       OR item_course_id <> enrollment_course_id
       OR order_learner_id <> enrollment_user_id THEN
        RAISE EXCEPTION 'Course payment link must match academy, course, and learner'
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_course_enrollment_payment_link_scope';
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION prevent_course_enrollment_payment_link_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Course enrollment payment links are immutable'
        USING ERRCODE = '55000',
              CONSTRAINT = 'ck_course_enrollment_payment_link_immutable';
END;
$$;

DROP TRIGGER IF EXISTS trg_course_enrollment_payment_link_scope ON course_enrollment_payment_links;
CREATE TRIGGER trg_course_enrollment_payment_link_scope
BEFORE INSERT OR UPDATE ON course_enrollment_payment_links
FOR EACH ROW
EXECUTE FUNCTION enforce_course_enrollment_payment_link_scope();

DROP TRIGGER IF EXISTS trg_course_enrollment_payment_link_immutable ON course_enrollment_payment_links;
CREATE TRIGGER trg_course_enrollment_payment_link_immutable
BEFORE UPDATE OR DELETE ON course_enrollment_payment_links
FOR EACH ROW
EXECUTE FUNCTION prevent_course_enrollment_payment_link_mutation();

COMMIT;
