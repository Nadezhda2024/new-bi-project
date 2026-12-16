DROP TABLE IF EXISTS mart.fct_funnel_cards CASCADE;

CREATE TABLE mart.fct_funnel_cards (
    report_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    period_start DATE NOT NULL REFERENCES mart.dim_date (date_id),
    period_end DATE NOT NULL REFERENCES mart.dim_date (date_id),
    nm_id BIGINT NOT NULL REFERENCES mart.dim_cards (nm_id),
    open_count INTEGER,
    cart_count INTEGER,
    order_count INTEGER,
    order_sum NUMERIC,
    buyout_count INTEGER,
    buyout_sum NUMERIC,
    cancel_count INTEGER,
    cancel_sum NUMERIC,
    cr_to_cart NUMERIC,
    cr_to_order NUMERIC,
    cr_buyout NUMERIC,
    avg_price NUMERIC,
    add_to_wishlist INTEGER,
    localization_percent NUMERIC,
    product_rating NUMERIC,
    feedback_rating NUMERIC,
    stocks_wb INTEGER,
    stocks_mp INTEGER,
    avg_orders_count_per_day NUMERIC,
    days_of_stock NUMERIC(12, 2),
    is_low_localization BOOLEAN,
    PRIMARY KEY (report_date, period_start, period_end, nm_id)
);

TRUNCATE TABLE mart.fct_funnel_cards CASCADE;

INSERT INTO mart.fct_funnel_cards (
    report_date, period_start, period_end, nm_id, open_count, cart_count,
    order_count, order_sum, buyout_count, buyout_sum, cancel_count, cancel_sum,
    cr_to_cart, cr_to_order, cr_buyout, avg_price, add_to_wishlist,
    localization_percent, product_rating, feedback_rating, stocks_wb, stocks_mp,
    avg_orders_count_per_day, days_of_stock, is_low_localization
)
SELECT
    funnel.period_end,
    funnel.period_start,
    funnel.period_end,
    funnel.nm_id,
    funnel.open_count,
    funnel.cart_count,
    funnel.order_count,
    funnel.order_sum,
    funnel.buyout_count,
    funnel.buyout_sum,
    funnel.cancel_count,
    funnel.cancel_sum,
    funnel.add_to_cart_percent,
    funnel.cart_to_order_percent,
    funnel.buyout_percent,
    funnel.avg_price,
    funnel.add_to_wishlist,
    funnel.localization_percent,
    funnel.product_rating,
    funnel.feedback_rating,
    funnel.stocks_wb,
    funnel.stocks_mp,
    funnel.avg_orders_count_per_day,
    ROUND(
        (
            COALESCE(funnel.stocks_wb, 0)
            + COALESCE(funnel.stocks_mp, 0)
        ) / NULLIF(funnel.avg_orders_count_per_day, 0),
        2
    ),
    COALESCE(funnel.localization_percent < 70, FALSE)
FROM core.fct_sales_funnel AS funnel;
