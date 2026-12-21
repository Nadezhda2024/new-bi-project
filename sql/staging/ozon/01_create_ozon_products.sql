CREATE TABLE IF NOT EXISTS staging.ozon_products (
    product_id BIGINT PRIMARY KEY,
    offer_id TEXT,
    sku BIGINT,
    name TEXT,
    description_category_id BIGINT,
    type_id BIGINT,
    barcodes TEXT[],
    price NUMERIC,
    old_price NUMERIC,
    min_price NUMERIC,
    vat TEXT,
    is_archived BOOLEAN,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
