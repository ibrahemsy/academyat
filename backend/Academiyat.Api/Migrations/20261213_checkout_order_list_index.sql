BEGIN;

-- Supports stable, bounded pagination of academy-wide order queues when
-- administrators filter by status or request the complete order history.
CREATE INDEX IF NOT EXISTS ix_marketplace_course_orders_academy_created
    ON marketplace_course_orders(academy_id, created_at DESC, id DESC);

COMMIT;
