CREATE TABLE IF NOT EXISTS staging.ozon_analytics_funnel (
    funnel_date DATE,
    sku BIGINT,
    product_name TEXT,
    ordered_units INT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (funnel_date, sku)
);
