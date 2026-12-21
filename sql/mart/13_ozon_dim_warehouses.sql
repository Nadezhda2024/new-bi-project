DROP TABLE IF EXISTS mart.ozon_dim_warehouses CASCADE;

CREATE TABLE mart.ozon_dim_warehouses (
    warehouse_id BIGINT PRIMARY KEY,
    warehouse_name TEXT NOT NULL,
    cluster_id BIGINT,
    cluster_name TEXT
);

WITH warehouse_source AS (
    SELECT
        warehouse_id,
        warehouse_name,
        cluster_id,
        cluster_name
    FROM core.ozon_fct_stocks

    UNION ALL

    SELECT
        warehouse_id,
        warehouse_name,
        NULL::BIGINT AS cluster_id,
        NULL::TEXT AS cluster_name
    FROM core.ozon_fct_orders
),
warehouses AS (
    SELECT DISTINCT ON (warehouse_id)
        warehouse_id,
        warehouse_name,
        cluster_id,
        cluster_name
    FROM warehouse_source
    WHERE warehouse_id IS NOT NULL
      AND warehouse_id <> 0
      AND warehouse_name IS NOT NULL
    ORDER BY
        warehouse_id,
        cluster_id NULLS LAST,
        warehouse_name
)
INSERT INTO mart.ozon_dim_warehouses (
    warehouse_id, warehouse_name, cluster_id, cluster_name
)
SELECT
    warehouse_id,
    warehouse_name,
    cluster_id,
    cluster_name
FROM warehouses

UNION ALL

SELECT
    0,
    'Неизвестный склад',
    NULL,
    NULL;
