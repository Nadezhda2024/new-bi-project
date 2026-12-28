CREATE TABLE IF NOT EXISTS staging.wb_promotions (
    promo_id BIGINT PRIMARY KEY,
    promo_name TEXT,
    start_date TIMESTAMPTZ,
    end_date TIMESTAMPTZ,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS staging.wb_promotion_items (
    promo_id BIGINT NOT NULL,
    nm_id BIGINT NOT NULL,
    promo_name TEXT,
    in_action BOOLEAN NOT NULL,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (promo_id, nm_id)
);
