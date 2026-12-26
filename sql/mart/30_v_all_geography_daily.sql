CREATE OR REPLACE VIEW mart.v_all_geography_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    orders.date::DATE AS order_date,
    orders.nm_id::TEXT AS item_key,
    COALESCE(NULLIF(BTRIM(orders.oblast_okrug_name), ''), 'Не указан') AS macro_region,
    COALESCE(NULLIF(BTRIM(orders.region_name), ''), 'Не указан') AS region_name,
    COALESCE(NULLIF(BTRIM(orders.warehouse_name), ''), 'Склад WB') AS warehouse_from,
    COUNT(*)::INTEGER AS ordered_units,
    COUNT(*) FILTER (
        WHERE COALESCE(orders.is_cancel, FALSE) = TRUE
    )::INTEGER AS cancelled_units,
    COALESCE(
        SUM(COALESCE(orders.finished_price, orders.price_with_disc, 0)),
        0
    )::NUMERIC(14, 2) AS ordered_sum
FROM core.fct_orders AS orders
WHERE orders.nm_id IS NOT NULL
GROUP BY 1, 2, 3, 4, 5, 6

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    (orders.created_at AT TIME ZONE 'Europe/Moscow')::DATE AS order_date,
    orders.sku::TEXT AS item_key,
    COALESCE(NULLIF(BTRIM(orders.cluster_to), ''), 'Не указан') AS macro_region,
    COALESCE(NULLIF(BTRIM(orders.cluster_to), ''), 'Не указан') AS region_name,
    COALESCE(NULLIF(BTRIM(orders.warehouse_name), ''), 'Не указан') AS warehouse_from,
    COALESCE(SUM(orders.quantity), 0)::INTEGER AS ordered_units,
    COALESCE(
        SUM(orders.quantity) FILTER (WHERE orders.status = 'cancelled'),
        0
    )::INTEGER AS cancelled_units,
    COALESCE(
        SUM(COALESCE(orders.price, 0) * COALESCE(orders.quantity, 0)),
        0
    )::NUMERIC(14, 2) AS ordered_sum
FROM core.ozon_fct_orders AS orders
WHERE orders.sku IS NOT NULL AND orders.sku <> 0
GROUP BY 1, 2, 3, 4, 5, 6;
