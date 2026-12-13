-- Enforce that the single-course checkout snapshot matches its persisted order line.
-- The active API creates one course per checkout; cart-wide settlement is not enabled.
BEGIN;

CREATE OR REPLACE FUNCTION enforce_marketplace_course_order_snapshot_line()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    target_order_id uuid;
    order_snapshot jsonb;
    line_count bigint;
    line_course_id text;
    line_title jsonb;
    line_amount bigint;
    line_discount bigint;
    line_total bigint;
    snapshot_amount bigint;
    snapshot_discount bigint;
    snapshot_total bigint;
BEGIN
    IF TG_TABLE_NAME = 'marketplace_course_orders' THEN
        target_order_id := NEW.id;
    ELSE
        target_order_id := NEW.order_id;
    END IF;

    SELECT course_snapshot
      INTO order_snapshot
      FROM marketplace_course_orders
     WHERE id = target_order_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    SELECT count(*), min(course_id), min(course_title::text)::jsonb,
           min(unit_amount_minor), min(discount_amount_minor), min(line_total_minor)
      INTO line_count, line_course_id, line_title,
           line_amount, line_discount, line_total
      FROM marketplace_course_order_items
     WHERE order_id = target_order_id;

    IF line_count <> 1 THEN
        RAISE EXCEPTION 'Course checkout order % must contain exactly one line item', target_order_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_marketplace_course_order_snapshot_single_line';
    END IF;

    IF jsonb_typeof(order_snapshot->'courseId') <> 'string'
       OR jsonb_typeof(order_snapshot->'title') <> 'object'
       OR jsonb_typeof(order_snapshot#>'{pricing,currencyCode}') <> 'string'
       OR jsonb_typeof(order_snapshot#>'{pricing,amountMinor}') <> 'number'
       OR jsonb_typeof(order_snapshot#>'{pricing,discountMinor}') <> 'number'
       OR jsonb_typeof(order_snapshot#>'{pricing,totalMinor}') <> 'number' THEN
        RAISE EXCEPTION 'Course checkout order % has an incomplete pricing snapshot', target_order_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_marketplace_course_order_snapshot_shape';
    END IF;

    snapshot_amount := (order_snapshot#>>'{pricing,amountMinor}')::bigint;
    snapshot_discount := (order_snapshot#>>'{pricing,discountMinor}')::bigint;
    snapshot_total := (order_snapshot#>>'{pricing,totalMinor}')::bigint;

    IF order_snapshot->>'courseId' IS DISTINCT FROM line_course_id
       OR order_snapshot->'title' IS DISTINCT FROM line_title
       OR snapshot_amount IS DISTINCT FROM line_amount
       OR snapshot_discount IS DISTINCT FROM line_discount
       OR snapshot_total IS DISTINCT FROM line_total THEN
        RAISE EXCEPTION 'Course checkout order % snapshot differs from its immutable line item', target_order_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_marketplace_course_order_snapshot_line_match';
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_marketplace_course_order_snapshot_line ON marketplace_course_orders;
CREATE CONSTRAINT TRIGGER trg_marketplace_course_order_snapshot_line
AFTER INSERT OR UPDATE ON marketplace_course_orders
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION enforce_marketplace_course_order_snapshot_line();

DROP TRIGGER IF EXISTS trg_marketplace_course_order_item_snapshot_line ON marketplace_course_order_items;
CREATE CONSTRAINT TRIGGER trg_marketplace_course_order_item_snapshot_line
AFTER INSERT ON marketplace_course_order_items
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION enforce_marketplace_course_order_snapshot_line();

COMMIT;
