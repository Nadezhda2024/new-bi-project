DROP TABLE IF EXISTS core.fct_sales_funnel CASCADE;

CREATE TABLE core.fct_sales_funnel (
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    nm_id BIGINT NOT NULL,
    open_count INTEGER,
    cart_count INTEGER,
    order_count INTEGER,
    order_sum NUMERIC,
    buyout_count INTEGER,
    buyout_sum NUMERIC,
    cancel_count INTEGER,
    cancel_sum NUMERIC,
    add_to_cart_percent NUMERIC,
    cart_to_order_percent NUMERIC,
    buyout_percent NUMERIC,
    avg_price NUMERIC,
    avg_orders_count_per_day NUMERIC,
    add_to_wishlist INTEGER,
    localization_percent NUMERIC,
    product_rating NUMERIC,
    feedback_rating NUMERIC,
    stocks_wb INTEGER,
    stocks_mp INTEGER,
    PRIMARY KEY (period_start, period_end, nm_id)
);

INSERT INTO core.fct_sales_funnel (
    period_start, period_end, nm_id, open_count, cart_count, order_count, order_sum,
    buyout_count, buyout_sum, cancel_count, cancel_sum, add_to_cart_percent,
    cart_to_order_percent, buyout_percent, avg_price, avg_orders_count_per_day,
    add_to_wishlist, localization_percent, product_rating, feedback_rating,
    stocks_wb, stocks_mp
)
SELECT
    period_start, period_end, nm_id, open_count, cart_count, order_count, order_sum,
    buyout_count, buyout_sum, cancel_count, cancel_sum, add_to_cart_percent,
    cart_to_order_percent, buyout_percent, avg_price, avg_orders_count_per_day,
    add_to_wishlist, localization_percent, product_rating, feedback_rating,
    stocks_wb, stocks_mp
FROM staging.raw_sales_funnel_products
ON CONFLICT (period_start, period_end, nm_id) DO UPDATE SET
    open_count = EXCLUDED.open_count,
    cart_count = EXCLUDED.cart_count,
    order_count = EXCLUDED.order_count,
    order_sum = EXCLUDED.order_sum,
    buyout_count = EXCLUDED.buyout_count,
    buyout_sum = EXCLUDED.buyout_sum,
    cancel_count = EXCLUDED.cancel_count,
    cancel_sum = EXCLUDED.cancel_sum,
    add_to_cart_percent = EXCLUDED.add_to_cart_percent,
    cart_to_order_percent = EXCLUDED.cart_to_order_percent,
    buyout_percent = EXCLUDED.buyout_percent,
    avg_price = EXCLUDED.avg_price,
    avg_orders_count_per_day = EXCLUDED.avg_orders_count_per_day,
    add_to_wishlist = EXCLUDED.add_to_wishlist,
    localization_percent = EXCLUDED.localization_percent,
    product_rating = EXCLUDED.product_rating,
    feedback_rating = EXCLUDED.feedback_rating,
    stocks_wb = EXCLUDED.stocks_wb,
    stocks_mp = EXCLUDED.stocks_mp;
