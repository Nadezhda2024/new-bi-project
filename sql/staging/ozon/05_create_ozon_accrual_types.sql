CREATE TABLE IF NOT EXISTS staging.ozon_accrual_types (
    type_id INT PRIMARY KEY,
    name TEXT,
    description TEXT,
    raw_payload JSONB NOT NULL,
    _row_hash TEXT NOT NULL,
    _loaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
