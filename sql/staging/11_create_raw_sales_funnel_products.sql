DROP TABLE IF EXISTS staging.raw_sales_funnel_products CASCADE;

CREATE TABLE staging.raw_sales_funnel_products (
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    nm_id BIGINT NOT NULL,
    title TEXT,
    vendor_code TEXT,
    brand_name TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    tags JSONB,
    product_rating NUMERIC(4, 2),
    feedback_rating NUMERIC(4, 2),
    stocks_wb INTEGER,
    stocks_mp INTEGER,
    stocks_balance_sum NUMERIC(14, 2),
    currency TEXT,
    open_count INTEGER,
    cart_count INTEGER,
    order_count INTEGER,
    order_sum NUMERIC(14, 2),
    buyout_count INTEGER,
    buyout_sum NUMERIC(14, 2),
    cancel_count INTEGER,
    cancel_sum NUMERIC(14, 2),
    avg_price NUMERIC(14, 2),
    avg_orders_count_per_day NUMERIC(10, 2),
    share_order_percent NUMERIC(8, 2),
    add_to_wishlist INTEGER,
    time_to_ready JSONB,
    localization_percent NUMERIC(8, 2),
    wb_club JSONB,
    add_to_cart_percent NUMERIC(8, 2),
    cart_to_order_percent NUMERIC(8, 2),
    buyout_percent NUMERIC(8, 2),
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_sales_funnel_products
        PRIMARY KEY (period_start, period_end, nm_id)
);

CREATE INDEX idx_staging_raw_sales_funnel_products_nm_id
    ON staging.raw_sales_funnel_products (nm_id);
CREATE INDEX idx_staging_raw_sales_funnel_products_period_start
    ON staging.raw_sales_funnel_products (period_start);

ALTER TABLE staging.raw_sales_funnel_products OWNER TO wb_user;
