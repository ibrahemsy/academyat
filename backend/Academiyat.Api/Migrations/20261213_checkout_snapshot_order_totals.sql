-- Bind every monetary field in the immutable course snapshot to the order row.
-- This closes the gap where the line item matched the snapshot but the snapshot
-- currency or order header totals could differ.
BEGIN;

CREATE OR REPLACE FUNCTION enforce_marketplace_course_order_snapshot_line()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    target_order_id uuid;
    order_snapshot jsonb;
    order_currency char(3);
    order_subtotal bigint;
    order_discount bigint;
    order_total bigint;
    line_count bigint;
    line_course_id text;
    line_title jsonb;
    line_amount bigint;
    line_discount bigint;
    line_total bigint;
    snapshot_currency text;
    snapshot_amount numeric;
    snapshot_discount numeric;
    snapshot_total numeric;
BEGIN
    IF TG_TABLE_NAME = 'marketplace_course_orders' THEN
        target_order_id := NEW.id;
    ELSE
        target_order_id := NEW.order_id;
    END IF;

    SELECT course_snapshot, currency_code, subtotal_minor, discount_minor, total_minor
      INTO order_snapshot, order_currency, order_subtotal, order_discount, order_total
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

    snapshot_currency := order_snapshot#>>'{pricing,currencyCode}';
    snapshot_amount := (order_snapshot#>>'{pricing,amountMinor}')::numeric;
    snapshot_discount := (order_snapshot#>>'{pricing,discountMinor}')::numeric;
    snapshot_total := (order_snapshot#>>'{pricing,totalMinor}')::numeric;

    IF order_snapshot->>'courseId' IS DISTINCT FROM line_course_id
       OR order_snapshot->'title' IS DISTINCT FROM line_title
       OR snapshot_currency IS DISTINCT FROM order_currency::text
       OR snapshot_amount <> trunc(snapshot_amount)
       OR snapshot_discount <> trunc(snapshot_discount)
       OR snapshot_total <> trunc(snapshot_total)
       OR snapshot_amount IS DISTINCT FROM line_amount::numeric
       OR snapshot_discount IS DISTINCT FROM line_discount::numeric
       OR snapshot_total IS DISTINCT FROM line_total::numeric
       OR snapshot_amount IS DISTINCT FROM order_subtotal::numeric
       OR snapshot_discount IS DISTINCT FROM order_discount::numeric
       OR snapshot_total IS DISTINCT FROM order_total::numeric THEN
        RAISE EXCEPTION 'Course checkout order % snapshot differs from its order and immutable line item', target_order_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_marketplace_course_order_snapshot_order_totals';
    END IF;

    RETURN NULL;
END;
$$;

COMMIT;
