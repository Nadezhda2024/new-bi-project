CREATE OR REPLACE VIEW mart.v_all_stocks_daily AS
WITH stock_rows AS (
SELECT
    'WB'::TEXT AS marketplace,
    stocks.snapshot_date,
    stocks.warehouse_id,
    COALESCE(sku.nm_id::TEXT, stocks.barcode) AS item_key,
    stocks.quantity AS available_stock,
    stocks.in_way_to_client,
    stocks.in_way_from_client,
    CASE
        WHEN warehouses.warehouse_name IN ('Склад WB', 'Склад WB РФ')
         AND NULLIF(BTRIM(stocks.region_name), '') IS NOT NULL
            THEN 'Склад WB (' || BTRIM(stocks.region_name) || ')'
        ELSE COALESCE(warehouses.warehouse_name, 'Не указан')
    END AS warehouse_name,
    COALESCE(
        NULLIF(BTRIM(stocks.region_name), ''),
        warehouses.warehouse_name,
        'Не указан'
    ) AS cluster_name
FROM mart.fct_stocks_daily_sku AS stocks
LEFT JOIN mart.dim_warehouses AS warehouses
    ON warehouses.warehouse_id = stocks.warehouse_id
LEFT JOIN mart.dim_sku AS sku
    ON sku.barcode = stocks.barcode

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    stocks.snapshot_date,
    stocks.warehouse_id,
    stocks.sku::TEXT AS item_key,
    stocks.available_stock_count AS available_stock,
    stocks.transit_stock_count AS in_way_to_client,
    stocks.return_from_customer_stock_count AS in_way_from_client,
    COALESCE(warehouses.warehouse_name, 'Не указан') AS warehouse_name,
    warehouses.cluster_name AS cluster_name
FROM mart.ozon_fct_stocks_daily_sku AS stocks
LEFT JOIN mart.ozon_dim_warehouses AS warehouses
    ON warehouses.warehouse_id = stocks.warehouse_id
)
SELECT
    marketplace,
    snapshot_date,
    stock_rows.warehouse_id AS warehouse_id,
    item_key,
    available_stock,
    in_way_to_client,
    in_way_from_client,
    stock_rows.warehouse_name AS warehouse_name,
    cluster_name,
    CASE
        WHEN marketplace = 'Ozon' AND stock_rows.warehouse_id < 0 THEN 'Возвратный ПВЗ'
        WHEN marketplace = 'WB'
         AND COALESCE(w.warehouse_name, '') NOT IN ('Склад WB', 'Склад WB РФ')
            THEN 'Склад СНГ'
        ELSE 'Склад FBO'
    END AS location_type,
    (snapshot_date = MAX(snapshot_date) OVER (PARTITION BY marketplace)) AS is_latest_snapshot
FROM stock_rows
LEFT JOIN mart.dim_warehouses AS w
    ON w.warehouse_id = stock_rows.warehouse_id;
