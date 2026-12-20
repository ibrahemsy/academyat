-- Keep order totals consistent with immutable line-item snapshots.
-- The deferred check permits order and its items to be inserted in one transaction.
BEGIN;

CREATE OR REPLACE FUNCTION enforce_marketplace_course_order_item_totals()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    target_order_id uuid;
    expected_subtotal bigint;
    expected_discount bigint;
    expected_total bigint;
    actual_count bigint;
    actual_subtotal numeric;
    actual_discount numeric;
    actual_total numeric;
BEGIN
    IF TG_TABLE_NAME = 'marketplace_course_orders' THEN
        target_order_id := NEW.id;
    ELSE
        target_order_id := NEW.order_id;
    END IF;

    SELECT subtotal_minor, discount_minor, total_minor
      INTO expected_subtotal, expected_discount, expected_total
      FROM marketplace_course_orders
     WHERE id = target_order_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    SELECT count(*),
           COALESCE(sum(unit_amount_minor), 0),
           COALESCE(sum(discount_amount_minor), 0),
           COALESCE(sum(line_total_minor), 0)
      INTO actual_count, actual_subtotal, actual_discount, actual_total
      FROM marketplace_course_order_items
     WHERE order_id = target_order_id;

    IF actual_count = 0
       OR actual_subtotal <> expected_subtotal
       OR actual_discount <> expected_discount
       OR actual_total <> expected_total THEN
        RAISE EXCEPTION 'Course order % totals do not match its immutable line items',
            target_order_id
            USING ERRCODE = '23514',
                  CONSTRAINT = 'ck_marketplace_course_order_item_totals';
    END IF;

    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION prevent_marketplace_course_order_item_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Course order line-item snapshots are immutable'
        USING ERRCODE = '55000',
              CONSTRAINT = 'ck_marketplace_course_order_items_immutable';
END;
$$;

DROP TRIGGER IF EXISTS trg_marketplace_course_order_totals ON marketplace_course_orders;
CREATE CONSTRAINT TRIGGER trg_marketplace_course_order_totals
AFTER INSERT OR UPDATE ON marketplace_course_orders
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION enforce_marketplace_course_order_item_totals();

DROP TRIGGER IF EXISTS trg_marketplace_course_order_item_totals ON marketplace_course_order_items;
CREATE CONSTRAINT TRIGGER trg_marketplace_course_order_item_totals
AFTER INSERT ON marketplace_course_order_items
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW
EXECUTE FUNCTION enforce_marketplace_course_order_item_totals();

DROP TRIGGER IF EXISTS trg_marketplace_course_order_items_immutable ON marketplace_course_order_items;
CREATE TRIGGER trg_marketplace_course_order_items_immutable
BEFORE UPDATE OR DELETE ON marketplace_course_order_items
FOR EACH ROW
EXECUTE FUNCTION prevent_marketplace_course_order_item_mutation();

COMMIT;
