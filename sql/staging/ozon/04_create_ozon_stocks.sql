CREATE TABLE IF NOT EXISTS staging.ozon_stocks (
    snapshot_date DATE DEFAULT CURRENT_DATE,
    sku BIGINT,
    offer_id TEXT,
    warehouse_id BIGINT,
    warehouse_name TEXT,
    cluster_id BIGINT,
    cluster_name TEXT,
    available_stock_count INT,
    valid_stock_count INT,
    transit_stock_count INT,
    return_from_customer_stock_count INT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (snapshot_date, sku, warehouse_id)
);
