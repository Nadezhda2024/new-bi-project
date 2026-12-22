CREATE OR REPLACE VIEW mart.v_all_orders_hourly AS
WITH wb_orders AS (
    SELECT
        'WB'::TEXT AS marketplace,
        CASE
            WHEN UPPER(BTRIM(warehouse_type)) IN ('FBO', 'FBS')
                THEN UPPER(BTRIM(warehouse_type))
            WHEN UPPER(BTRIM(warehouse_type)) LIKE '%WB%' THEN 'FBO'
            WHEN UPPER(BTRIM(warehouse_type)) LIKE '%SELLER%'
              OR UPPER(BTRIM(warehouse_type)) LIKE '%ПРОДАВЦ%' THEN 'FBS'
        END AS delivery_schema,
        (date AT TIME ZONE 'Europe/Moscow')::DATE AS order_date,
        EXTRACT(
            HOUR FROM date AT TIME ZONE 'Europe/Moscow'
        )::INTEGER AS hour_id,
        COALESCE(
            NULLIF(BTRIM(barcode), ''),
            'UNKNOWN'
        ) AS item_key,
        1::INTEGER AS ordered_units
    FROM core.fct_orders
    WHERE date IS NOT NULL
)
SELECT
    marketplace,
    delivery_schema,
    order_date,
    hour_id,
    item_key,
    ordered_units
FROM wb_orders
WHERE delivery_schema IN ('FBO', 'FBS')

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    delivery_schema,
    (created_at AT TIME ZONE 'Europe/Moscow')::DATE AS order_date,
    EXTRACT(
        HOUR FROM created_at AT TIME ZONE 'Europe/Moscow'
    )::INTEGER AS hour_id,
    sku::TEXT AS item_key,
    quantity AS ordered_units
FROM core.ozon_fct_orders
WHERE created_at IS NOT NULL;
