CREATE TABLE IF NOT EXISTS staging.cost_prices (
    valid_from DATE,
    supplier_article TEXT,
    subject_name TEXT,
    barcode TEXT,
    cost_price NUMERIC(12, 2),
    comment TEXT,
    _loaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT PRIMARY KEY
);
