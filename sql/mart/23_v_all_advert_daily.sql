CREATE OR REPLACE VIEW mart.v_all_advert_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    date AS stat_date,
    advert_id AS campaign_id,
    nm_id::TEXT AS item_key,
    views,
    clicks,
    ad_spend,
    total_attributed_orders AS ad_orders,
    ad_orders_sum
FROM mart.fct_advert_daily_cards

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    stat_date,
    campaign_id,
    sku::TEXT AS item_key,
    views,
    clicks,
    ad_spend,
    orders AS ad_orders,
    ad_orders_sum
FROM mart.ozon_fct_advert_daily_cards;
