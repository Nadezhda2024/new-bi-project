DROP TABLE IF EXISTS mart.ozon_fct_orders_daily_sku CASCADE;

CREATE TABLE mart.ozon_fct_orders_daily_sku (
    order_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    delivery_schema TEXT NOT NULL,
    sku BIGINT NOT NULL REFERENCES mart.ozon_dim_cards (sku),
    ordered_units BIGINT NOT NULL,
    ordered_sum NUMERIC(16, 2) NOT NULL,
    delivered_units BIGINT NOT NULL,
    delivered_sum NUMERIC(16, 2) NOT NULL,
    cancelled_units BIGINT NOT NULL,
    cancelled_sum NUMERIC(16, 2) NOT NULL,
    payout_sum NUMERIC(16, 2) NOT NULL,
    commission_sum NUMERIC(16, 2) NOT NULL,
    PRIMARY KEY (order_date, delivery_schema, sku)
);

INSERT INTO mart.ozon_fct_orders_daily_sku (
    order_date, delivery_schema, sku, ordered_units, ordered_sum,
    delivered_units, delivered_sum, cancelled_units, cancelled_sum,
    payout_sum, commission_sum
)
SELECT
    created_at::DATE AS order_date,
    delivery_schema,
    sku,
    COALESCE(SUM(quantity), 0),
    COALESCE(SUM(price * quantity), 0),
    COALESCE(SUM(quantity) FILTER (
        WHERE status = 'delivered'
    ), 0),
    COALESCE(SUM(price * quantity) FILTER (
        WHERE status = 'delivered'
    ), 0),
    COALESCE(SUM(quantity) FILTER (
        WHERE status = 'cancelled'
    ), 0),
    COALESCE(SUM(price * quantity) FILTER (
        WHERE status = 'cancelled'
    ), 0),
    COALESCE(SUM(payout), 0),
    COALESCE(SUM(commission_amount), 0)
FROM core.ozon_fct_orders
WHERE created_at IS NOT NULL
GROUP BY created_at::DATE, delivery_schema, sku;
