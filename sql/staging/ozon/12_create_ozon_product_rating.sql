CREATE TABLE IF NOT EXISTS staging.ozon_product_rating (
    sku BIGINT PRIMARY KEY,
    rating NUMERIC(5,2),
    groups JSONB,
    raw_payload JSONB,
    _row_hash TEXT,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);
