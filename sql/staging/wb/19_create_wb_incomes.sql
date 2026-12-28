CREATE TABLE IF NOT EXISTS staging.wb_incomes (
    income_id BIGINT NOT NULL,
    income_date TIMESTAMPTZ,
    last_change_date TIMESTAMPTZ,
    barcode TEXT NOT NULL,
    nm_id BIGINT NOT NULL,
    quantity INTEGER,
    warehouse_name TEXT,
    status TEXT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (income_id, barcode, nm_id)
);
