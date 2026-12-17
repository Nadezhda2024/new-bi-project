DROP TABLE IF EXISTS mart.dim_geography CASCADE;
DROP TABLE IF EXISTS mart.dim_warehouses CASCADE;

CREATE TABLE mart.dim_warehouses (
    warehouse_id INTEGER PRIMARY KEY,
    warehouse_name TEXT NOT NULL UNIQUE
);

WITH warehouse_names AS (
    SELECT NULLIF(BTRIM(warehouse_name), '') AS warehouse_name
    FROM core.fct_orders
    WHERE NULLIF(BTRIM(warehouse_name), '') IS NOT NULL
    UNION
    SELECT NULLIF(BTRIM(warehouse_name), '')
    FROM core.fct_sales
    WHERE NULLIF(BTRIM(warehouse_name), '') IS NOT NULL
    UNION
    SELECT NULLIF(BTRIM(warehouse_name), '')
    FROM core.fct_stocks
    WHERE NULLIF(BTRIM(warehouse_name), '') IS NOT NULL
    UNION
    SELECT NULLIF(BTRIM(warehouse_name), '')
    FROM core.fct_stock_history_daily
    WHERE NULLIF(BTRIM(warehouse_name), '') IS NOT NULL
),
numbered_warehouses AS (
    SELECT
        ROW_NUMBER() OVER (ORDER BY warehouse_name)::INTEGER AS warehouse_id,
        warehouse_name
    FROM warehouse_names
)
INSERT INTO mart.dim_warehouses (warehouse_id, warehouse_name)
SELECT warehouse_id, warehouse_name
FROM numbered_warehouses;
