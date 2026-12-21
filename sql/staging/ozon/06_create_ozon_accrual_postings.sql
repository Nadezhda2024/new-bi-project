CREATE TABLE IF NOT EXISTS staging.ozon_accrual_postings (
    posting_number TEXT,
    accrual_date DATE,
    type_id INT,
    sku BIGINT,
    quantity INT,
    accrued_amount NUMERIC,
    accrued_currency TEXT,
    seller_price NUMERIC,
    seller_price_currency TEXT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (posting_number, accrual_date, type_id, sku)
);
