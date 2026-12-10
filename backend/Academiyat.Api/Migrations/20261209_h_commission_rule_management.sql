-- Versioned commission rules with deterministic creator/country/product matching.
BEGIN;

CREATE INDEX IF NOT EXISTS ix_marketplace_commission_rules_match
    ON marketplace_commission_rules
       (product_type, creator_profile_id, country_code, effective_from DESC);

CREATE INDEX IF NOT EXISTS ix_marketplace_commission_rules_active
    ON marketplace_commission_rules (effective_from, effective_until)
    WHERE effective_until IS NULL;

COMMIT;
