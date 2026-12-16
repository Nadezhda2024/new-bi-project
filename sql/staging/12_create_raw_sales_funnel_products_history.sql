DROP TABLE IF EXISTS staging.raw_sales_funnel_products_history CASCADE;

CREATE TABLE staging.raw_sales_funnel_products_history (
    nm_id BIGINT NOT NULL,
    date DATE NOT NULL,
    title TEXT,
    vendor_code TEXT,
    brand_name TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    currency TEXT,
    open_count INTEGER,
    cart_count INTEGER,
    order_count INTEGER,
    order_sum NUMERIC(14, 2),
    buyout_count INTEGER,
    buyout_sum NUMERIC(14, 2),
    buyout_percent NUMERIC(8, 2),
    add_to_cart_conversion NUMERIC(8, 2),
    cart_to_order_conversion NUMERIC(8, 2),
    add_to_wishlist_count INTEGER,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_sales_funnel_products_history
        PRIMARY KEY (nm_id, date)
);

CREATE INDEX idx_staging_raw_sales_funnel_products_history_date
    ON staging.raw_sales_funnel_products_history (date);

ALTER TABLE staging.raw_sales_funnel_products_history OWNER TO wb_user;
