CREATE OR REPLACE VIEW mart.v_all_orders_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    order_date,
    model AS delivery_schema,
    COALESCE(sku.nm_id::TEXT, orders.barcode) AS item_key,
    orders_qty AS ordered_units,
    orders_sum AS ordered_sum,
    0::BIGINT AS delivered_units,
    0::NUMERIC(16, 2) AS delivered_sum,
    cancels_qty AS cancelled_units,
    0::NUMERIC(16, 2) AS cancelled_sum
FROM mart.fct_orders_daily_sku AS orders
LEFT JOIN mart.dim_sku AS sku ON sku.barcode = orders.barcode

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    order_date,
    delivery_schema,
    sku::TEXT AS item_key,
    ordered_units,
    ordered_sum,
    delivered_units,
    delivered_sum,
    cancelled_units,
    cancelled_sum
FROM mart.ozon_fct_orders_daily_sku;
