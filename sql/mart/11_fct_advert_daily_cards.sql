DROP TABLE IF EXISTS mart.fct_advert_daily_cards CASCADE;

CREATE TABLE mart.fct_advert_daily_cards (
    date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    advert_id BIGINT NOT NULL REFERENCES mart.dim_adverts (advert_id),
    nm_id BIGINT NOT NULL REFERENCES mart.dim_cards (nm_id),
    item_key TEXT NOT NULL,
    views BIGINT NOT NULL,
    clicks BIGINT NOT NULL,
    ctr NUMERIC(10, 4),
    cpc NUMERIC(14, 4),
    ad_spend NUMERIC(16, 2) NOT NULL,
    direct_atbs BIGINT NOT NULL,
    multicard_atbs BIGINT NOT NULL,
    associated_atbs BIGINT NOT NULL,
    direct_orders BIGINT NOT NULL,
    multicard_orders BIGINT NOT NULL,
    associated_orders BIGINT NOT NULL,
    total_attributed_orders BIGINT NOT NULL,
    ad_orders_sum NUMERIC(16, 2) NOT NULL,
    direct_sum_price NUMERIC(16, 2) NOT NULL,
    multicard_sum_price NUMERIC(16, 2) NOT NULL,
    associated_sum_price NUMERIC(16, 2) NOT NULL,
    pos_median NUMERIC,
    pos_noboost_median NUMERIC,
    pos_lift NUMERIC,
    drr_orders_percent NUMERIC(12, 4),
    drr_buyout_percent NUMERIC(12, 4),
    attributed_roas NUMERIC(14, 4),
    breakeven_roas NUMERIC(14, 4),
    max_cpo_rub NUMERIC(16, 2),
    PRIMARY KEY (date, advert_id, nm_id)
);

CREATE INDEX IF NOT EXISTS idx_fct_advert_daily_cards_item_key
ON mart.fct_advert_daily_cards (item_key);

TRUNCATE TABLE mart.fct_advert_daily_cards CASCADE;

WITH stats AS (
    SELECT
        date,
        advert_id,
        nm_id,
        COALESCE(SUM(views) FILTER (WHERE conversion_type = 'direct'), 0) AS views,
        COALESCE(SUM(clicks) FILTER (WHERE conversion_type = 'direct'), 0) AS clicks,
        COALESCE(SUM(sum) FILTER (WHERE conversion_type = 'direct'), 0) AS ad_spend,
        COALESCE(SUM(atbs) FILTER (WHERE conversion_type = 'direct'), 0) AS direct_atbs,
        COALESCE(SUM(atbs) FILTER (WHERE conversion_type = 'multicard'), 0) AS multicard_atbs,
        COALESCE(SUM(atbs) FILTER (WHERE conversion_type = 'associated'), 0) AS associated_atbs,
        COALESCE(SUM(orders) FILTER (WHERE conversion_type = 'direct'), 0) AS direct_orders,
        COALESCE(SUM(orders) FILTER (WHERE conversion_type = 'multicard'), 0) AS multicard_orders,
        COALESCE(SUM(orders) FILTER (WHERE conversion_type = 'associated'), 0) AS associated_orders,
        COALESCE(SUM(sum_price) FILTER (
            WHERE conversion_type IN ('direct', 'associated')
        ), 0) AS ad_orders_sum,
        COALESCE(SUM(sum_price) FILTER (WHERE conversion_type = 'direct'), 0) AS direct_sum_price,
        COALESCE(SUM(sum_price) FILTER (WHERE conversion_type = 'multicard'), 0) AS multicard_sum_price,
        COALESCE(SUM(sum_price) FILTER (WHERE conversion_type = 'associated'), 0) AS associated_sum_price
    FROM core.fct_advert_stats
    GROUP BY date, advert_id, nm_id
),
positions AS (
    SELECT date, advert_id, nm_id, pos_median, pos_noboost_median
    FROM core.fct_advert_positions
),
buyout_rate AS (
    SELECT DISTINCT ON (nm_id)
        nm_id,
        buyout_percent / 100.0 AS buyout_ratio
    FROM core.fct_sales_funnel
    ORDER BY nm_id, period_end DESC, period_start DESC
),
card_profit AS (
    SELECT
        sku.nm_id,
        SUM(pnl.marginal_profit) / NULLIF(SUM(pnl.buyout_qty), 0) AS margin_per_buyout,
        SUM(pnl.marginal_profit) / NULLIF(SUM(pnl.net_revenue), 0) AS margin_ratio
    FROM mart.fct_sales_pnl_daily_sku AS pnl
    JOIN mart.dim_sku AS sku USING (barcode)
    WHERE sku.nm_id <> 0
    GROUP BY sku.nm_id
)
INSERT INTO mart.fct_advert_daily_cards (
    date, advert_id, nm_id, item_key, views, clicks, ctr, cpc, ad_spend, direct_atbs,
    multicard_atbs, associated_atbs, direct_orders, multicard_orders, associated_orders,
    total_attributed_orders, ad_orders_sum, direct_sum_price, multicard_sum_price, associated_sum_price,
    pos_median, pos_noboost_median, pos_lift, drr_orders_percent,
    drr_buyout_percent, attributed_roas, breakeven_roas, max_cpo_rub
)
SELECT
    stats.date,
    stats.advert_id,
    stats.nm_id,
    stats.nm_id::TEXT AS item_key,
    stats.views,
    stats.clicks,
    ROUND(100.0 * stats.clicks / NULLIF(stats.views, 0), 4),
    ROUND(stats.ad_spend / NULLIF(stats.clicks, 0), 4),
    stats.ad_spend,
    stats.direct_atbs,
    stats.multicard_atbs,
    stats.associated_atbs,
    stats.direct_orders,
    stats.multicard_orders,
    stats.associated_orders,
    stats.direct_orders + stats.multicard_orders + stats.associated_orders,
    stats.ad_orders_sum,
    stats.direct_sum_price,
    stats.multicard_sum_price,
    stats.associated_sum_price,
    positions.pos_median,
    positions.pos_noboost_median,
    positions.pos_noboost_median - positions.pos_median,
    ROUND(100.0 * stats.ad_spend / NULLIF(stats.ad_orders_sum, 0), 4),
    ROUND(
        100.0 * stats.ad_spend
        / NULLIF(stats.ad_orders_sum * buyout_rate.buyout_ratio, 0),
        4
    ),
    ROUND(stats.ad_orders_sum / NULLIF(stats.ad_spend, 0), 4),
    CASE
        WHEN card_profit.margin_ratio > 0
        THEN ROUND(1.0 / card_profit.margin_ratio, 4)
        ELSE NULL
    END,
    GREATEST(
        0,
        ROUND(card_profit.margin_per_buyout * buyout_rate.buyout_ratio, 2)
    )
FROM stats
LEFT JOIN positions USING (date, advert_id, nm_id)
LEFT JOIN buyout_rate USING (nm_id)
LEFT JOIN card_profit USING (nm_id);

INSERT INTO mart.fct_advert_daily_cards (
    date, advert_id, nm_id, item_key, views, clicks, ctr, cpc, ad_spend, direct_atbs,
    multicard_atbs, associated_atbs, direct_orders, multicard_orders, associated_orders,
    total_attributed_orders, ad_orders_sum, direct_sum_price, multicard_sum_price,
    associated_sum_price, pos_median, pos_noboost_median, pos_lift, drr_orders_percent,
    drr_buyout_percent, attributed_roas, breakeven_roas, max_cpo_rub
)
SELECT
    COALESCE(sale_date, order_date)::DATE AS date,
    -1 AS advert_id,
    0 AS nm_id,
    'UNKNOWN' AS item_key,
    0 AS views,
    0 AS clicks,
    NULL AS ctr,
    NULL AS cpc,
    SUM(deduction) AS ad_spend,
    0 AS direct_atbs,
    0 AS multicard_atbs,
    0 AS associated_atbs,
    0 AS direct_orders,
    0 AS multicard_orders,
    0 AS associated_orders,
    0 AS total_attributed_orders,
    0 AS ad_orders_sum,
    0 AS direct_sum_price,
    0 AS multicard_sum_price,
    0 AS associated_sum_price,
    NULL AS pos_median,
    NULL AS pos_noboost_median,
    NULL AS pos_lift,
    NULL AS drr_orders_percent,
    NULL AS drr_buyout_percent,
    NULL AS attributed_roas,
    NULL AS breakeven_roas,
    NULL AS max_cpo_rub
FROM core.fct_financial_reports
WHERE bonus_type_name ILIKE '%WB Продвижение%'
  AND COALESCE(sale_date, order_date)::DATE IS NOT NULL
  AND NOT EXISTS (
      SELECT 1
      FROM mart.fct_advert_daily_cards AS existing
      WHERE existing.date = COALESCE(sale_date, order_date)::DATE
  )
GROUP BY COALESCE(sale_date, order_date)::DATE;
