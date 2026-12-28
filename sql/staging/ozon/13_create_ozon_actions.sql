CREATE TABLE IF NOT EXISTS staging.ozon_actions (
    action_id TEXT PRIMARY KEY,
    action_title TEXT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS staging.ozon_action_products (
    action_id TEXT NOT NULL,
    sku BIGINT NOT NULL,
    price NUMERIC(16, 2),
    action_price NUMERIC(16, 2),
    max_action_price NUMERIC(16, 2),
    stock INTEGER,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (action_id, sku)
);
