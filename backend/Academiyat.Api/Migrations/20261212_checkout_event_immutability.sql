-- Payment events are the immutable financial audit trail for checkout.
BEGIN;

CREATE OR REPLACE FUNCTION prevent_marketplace_course_payment_event_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Course payment events are append-only'
        USING ERRCODE = '55000',
              CONSTRAINT = 'ck_marketplace_course_payment_events_immutable';
END;
$$;

DROP TRIGGER IF EXISTS trg_marketplace_course_payment_events_immutable
    ON marketplace_course_payment_events;
CREATE TRIGGER trg_marketplace_course_payment_events_immutable
BEFORE UPDATE OR DELETE ON marketplace_course_payment_events
FOR EACH ROW
EXECUTE FUNCTION prevent_marketplace_course_payment_event_mutation();

DROP TRIGGER IF EXISTS trg_marketplace_course_payment_events_no_truncate
    ON marketplace_course_payment_events;
CREATE TRIGGER trg_marketplace_course_payment_events_no_truncate
BEFORE TRUNCATE ON marketplace_course_payment_events
FOR EACH STATEMENT
EXECUTE FUNCTION prevent_marketplace_course_payment_event_mutation();

COMMIT;
