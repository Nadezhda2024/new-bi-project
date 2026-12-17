CREATE TABLE IF NOT EXISTS staging.raw_stock_history_daily (
    snapshot_date DATE NOT NULL,
    supplier_article TEXT,
    title TEXT,
    nm_id BIGINT,
    subject_name TEXT,
    brand_name TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    quantity INTEGER,
    source_filename TEXT NOT NULL,
    _row_hash TEXT NOT NULL UNIQUE,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_stock_history_daily_date
    ON staging.raw_stock_history_daily (snapshot_date);
CREATE INDEX IF NOT EXISTS idx_staging_raw_stock_history_daily_nm_id
    ON staging.raw_stock_history_daily (nm_id);

CREATE TABLE IF NOT EXISTS staging.raw_stock_history_metrics (
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    supplier_article TEXT,
    title TEXT,
    nm_id BIGINT,
    subject_name TEXT,
    brand_name TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    availability TEXT,
    order_count INTEGER,
    order_sum NUMERIC(14, 2),
    buyout_count INTEGER,
    buyout_sum NUMERIC(14, 2),
    buyout_percent NUMERIC(8, 2),
    avg_orders_count_per_day NUMERIC(10, 2),
    avg_orders_count_total NUMERIC(10, 2),
    quantity INTEGER,
    stock_amount NUMERIC(14, 2),
    stock_first_fixed_date TEXT,
    current_stock_turnover TEXT,
    average_stock_turnover TEXT,
    in_way_to_client INTEGER,
    in_way_from_client INTEGER,
    current_price_with_discount NUMERIC(14, 2),
    stock_absence_time TEXT,
    source_filename TEXT NOT NULL,
    _row_hash TEXT NOT NULL UNIQUE,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_stock_history_metrics_nm_id
    ON staging.raw_stock_history_metrics (nm_id);
CREATE INDEX IF NOT EXISTS idx_staging_raw_stock_history_metrics_period
    ON staging.raw_stock_history_metrics (period_start, period_end);

ALTER TABLE staging.raw_stock_history_daily OWNER TO wb_user;
ALTER TABLE staging.raw_stock_history_metrics OWNER TO wb_user;
