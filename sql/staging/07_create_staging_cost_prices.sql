CREATE TABLE IF NOT EXISTS staging.cost_prices (
    valid_from DATE,
    supplier_article TEXT,
    subject_name TEXT,
    barcode TEXT,
    cost_price NUMERIC(14, 2),
    comment TEXT,
    _loaded_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT PRIMARY KEY
);

ALTER TABLE staging.cost_prices
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);
