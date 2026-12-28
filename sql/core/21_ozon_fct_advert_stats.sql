DROP TABLE IF EXISTS core.ozon_fct_advert_stats CASCADE;

CREATE TABLE core.ozon_fct_advert_stats (
    stat_date DATE NOT NULL,
    campaign_id BIGINT NOT NULL,
    sku BIGINT NOT NULL,
    views INTEGER NOT NULL,
    clicks INTEGER NOT NULL,
    ctr NUMERIC(10, 4),
    avg_bid NUMERIC(14, 4),
    money_spent NUMERIC(16, 2) NOT NULL,
    orders INTEGER NOT NULL,
    orders_money NUMERIC(16, 2) NOT NULL,
    PRIMARY KEY (stat_date, campaign_id, sku)
);

INSERT INTO core.ozon_fct_advert_stats (
    stat_date, campaign_id, sku, views, clicks, ctr, avg_bid,
    money_spent, orders, orders_money
)
SELECT
    stat_date,
    campaign_id,
    sku,
    COALESCE(views, 0) AS views,
    COALESCE(clicks, 0) AS clicks,
    ctr,
    avg_bid,
    COALESCE(money_spent, 0) AS money_spent,
    COALESCE(orders, 0) AS orders,
    COALESCE(orders_money, 0) AS orders_money
FROM staging.ozon_advert_stats
WHERE stat_date IS NOT NULL
  AND campaign_id IS NOT NULL
  AND sku IS NOT NULL;
