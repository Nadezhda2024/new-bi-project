DROP TABLE IF EXISTS mart.ozon_fct_advert_daily_cards CASCADE;

CREATE TABLE mart.ozon_fct_advert_daily_cards (
    stat_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    campaign_id BIGINT NOT NULL
        REFERENCES mart.ozon_dim_adverts (campaign_id),
    sku BIGINT NOT NULL REFERENCES mart.ozon_dim_cards (sku),
    views BIGINT NOT NULL,
    clicks BIGINT NOT NULL,
    ctr NUMERIC(10, 4),
    cpc NUMERIC(14, 4),
    ad_spend NUMERIC(16, 2) NOT NULL,
    orders BIGINT NOT NULL,
    ad_orders_sum NUMERIC(16, 2) NOT NULL,
    drr_orders_percent NUMERIC(12, 4),
    attributed_roas NUMERIC(14, 4),
    PRIMARY KEY (stat_date, campaign_id, sku)
);

WITH stats AS (
    SELECT
        stat_date,
        campaign_id,
        COALESCE(sku, 0) AS sku,
        COALESCE(SUM(views), 0) AS views,
        COALESCE(SUM(clicks), 0) AS clicks,
        COALESCE(SUM(money_spent), 0) AS ad_spend,
        COALESCE(SUM(orders), 0) AS orders,
        COALESCE(SUM(orders_money), 0) AS ad_orders_sum
    FROM core.ozon_fct_advert_stats
    GROUP BY stat_date, campaign_id, COALESCE(sku, 0)
),
accruals AS (
    SELECT
        accrual_date AS stat_date,
        0 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id = 41
      AND accrual_date NOT IN (SELECT DISTINCT stat_date FROM stats)
    GROUP BY accrual_date

    UNION ALL

    SELECT
        accrual_date AS stat_date,
        -74 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id = 74
    GROUP BY accrual_date

    UNION ALL

    SELECT
        accrual_date AS stat_date,
        -54 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id IN (54, 33)
    GROUP BY accrual_date

    UNION ALL

    SELECT
        accrual_date AS stat_date,
        -3 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id IN (3, 4)
    GROUP BY accrual_date

    UNION ALL

    SELECT
        accrual_date AS stat_date,
        -130 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id = 130
    GROUP BY accrual_date

    UNION ALL

    SELECT
        accrual_date AS stat_date,
        -19 AS campaign_id,
        0 AS sku,
        0 AS views,
        0 AS clicks,
        ABS(SUM(total_amount)) AS ad_spend,
        0 AS orders,
        0 AS ad_orders_sum
    FROM core.ozon_fct_financial_reports
    WHERE type_id IN (19, 23, 87)
    GROUP BY accrual_date
),
sources AS (
    SELECT * FROM stats
    UNION ALL
    SELECT * FROM accruals
)
INSERT INTO mart.ozon_fct_advert_daily_cards (
    stat_date, campaign_id, sku, views, clicks, ctr, cpc,
    ad_spend, orders, ad_orders_sum, drr_orders_percent,
    attributed_roas
)
SELECT
    stat_date,
    campaign_id,
    sku,
    views,
    clicks,
    ROUND(100.0 * clicks / NULLIF(views, 0), 4),
    ROUND(ad_spend / NULLIF(clicks, 0), 4),
    ad_spend,
    orders,
    ad_orders_sum,
    ROUND(100.0 * ad_spend / NULLIF(ad_orders_sum, 0), 4),
    ROUND(ad_orders_sum / NULLIF(ad_spend, 0), 4)
FROM sources;
