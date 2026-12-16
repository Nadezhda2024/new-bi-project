DROP TABLE IF EXISTS mart.fct_orders_daily_sku CASCADE;

CREATE TABLE mart.fct_orders_daily_sku (
    order_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    hour_id INTEGER NOT NULL REFERENCES mart.dim_times (hour_id),
    barcode TEXT NOT NULL REFERENCES mart.dim_sku (barcode),
    warehouse_id INTEGER NOT NULL REFERENCES mart.dim_warehouses (warehouse_id),
    model TEXT NOT NULL CHECK (model IN ('FBO', 'FBS', 'UNKNOWN')),
    country_name TEXT NOT NULL,
    oblast_okrug_name TEXT NOT NULL,
    region_name TEXT NOT NULL,
    orders_qty BIGINT NOT NULL,
    orders_sum NUMERIC(16, 2) NOT NULL,
    cancels_qty BIGINT NOT NULL,
    cancels_sum NUMERIC(16, 2) NOT NULL,
    PRIMARY KEY (
        order_date, hour_id, barcode, warehouse_id, model,
        country_name, oblast_okrug_name, region_name
    )
);

TRUNCATE TABLE mart.fct_orders_daily_sku CASCADE;

WITH normalized_orders AS (
    SELECT
        orders.date::DATE AS order_date,
        EXTRACT(HOUR FROM orders.date)::INTEGER AS hour_id,
        COALESCE(sku.barcode, 'UNKNOWN') AS barcode,
        warehouse.warehouse_id AS warehouse_id,
        CASE
            WHEN UPPER(BTRIM(orders.warehouse_type)) IN ('FBO', 'FBS')
                THEN UPPER(BTRIM(orders.warehouse_type))
            WHEN UPPER(BTRIM(orders.warehouse_type)) LIKE '%WB%' THEN 'FBO'
            WHEN UPPER(BTRIM(orders.warehouse_type)) LIKE '%SELLER%'
              OR UPPER(BTRIM(orders.warehouse_type)) LIKE '%ПРОДАВЦ%' THEN 'FBS'
            ELSE 'UNKNOWN'
        END AS model,
        COALESCE(NULLIF(BTRIM(orders.country_name), ''), 'UNKNOWN') AS country_name,
        COALESCE(
            NULLIF(NULLIF(BTRIM(orders.oblast_okrug_name), ''), 'UNKNOWN'),
            NULLIF(BTRIM(orders.country_name), ''),
            'UNKNOWN'
        ) AS oblast_okrug_name,
        COALESCE(NULLIF(BTRIM(orders.region_name), ''), 'UNKNOWN') AS region_name,
        orders.total_price,
        orders.is_cancel
    FROM core.fct_orders AS orders
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = NULLIF(BTRIM(orders.barcode), '')
    LEFT JOIN mart.dim_warehouses AS warehouse
        ON warehouse.warehouse_name =
            NULLIF(BTRIM(orders.warehouse_name), '')
    WHERE orders.date IS NOT NULL
)
INSERT INTO mart.fct_orders_daily_sku (
    order_date, hour_id, barcode, warehouse_id, model, country_name,
    oblast_okrug_name, region_name, orders_qty, orders_sum, cancels_qty, cancels_sum
)
SELECT
    order_date,
    hour_id,
    barcode,
    warehouse_id,
    model,
    country_name,
    oblast_okrug_name,
    region_name,
    COUNT(*),
    COALESCE(SUM(total_price), 0),
    COUNT(*) FILTER (WHERE is_cancel IS TRUE),
    COALESCE(SUM(total_price) FILTER (WHERE is_cancel IS TRUE), 0)
FROM normalized_orders
GROUP BY
    order_date, hour_id, barcode, warehouse_id, model,
    country_name, oblast_okrug_name, region_name;
