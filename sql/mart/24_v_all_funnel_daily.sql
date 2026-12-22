DROP VIEW IF EXISTS mart.v_all_funnel_daily CASCADE;
CREATE OR REPLACE VIEW mart.v_all_funnel_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    period_start,
    period_end,
    period_end AS funnel_date,
    nm_id::TEXT AS item_key,
    open_count,
    cart_count,
    order_count,
    order_sum,
    buyout_count,
    buyout_sum,
    cancel_count,
    cancel_sum,
    add_to_cart_percent,
    cart_to_order_percent,
    buyout_percent,
    avg_price,
    add_to_wishlist,
    localization_percent,
    product_rating,
    feedback_rating,
    stocks_wb,
    stocks_mp
FROM core.fct_sales_funnel;
