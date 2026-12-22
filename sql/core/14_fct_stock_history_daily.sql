DROP TABLE IF EXISTS core.fct_stock_history_daily CASCADE;

CREATE TABLE core.fct_stock_history_daily (
    snapshot_date DATE NOT NULL,
    nm_id BIGINT,
    chrt_id BIGINT,
    barcode TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    stock_type TEXT,
    quantity INTEGER,
    in_way_to_client INTEGER,
    in_way_from_client INTEGER,
    PRIMARY KEY (snapshot_date, nm_id, tech_size, warehouse_name)
);

INSERT INTO core.fct_stock_history_daily (
    snapshot_date, nm_id, chrt_id, barcode, tech_size, warehouse_name,
    stock_type, quantity, in_way_to_client, in_way_from_client
)
SELECT
    history.snapshot_date,
    history.nm_id,
    MAX(sku.chrt_id),
    MAX(sku.barcode),
    COALESCE(sku.tech_size, history.tech_size),
    history.warehouse_name,
    'wb',
    SUM(COALESCE(history.quantity, 0)),
    0,
    0
FROM staging.raw_stock_history_daily AS history
LEFT JOIN LATERAL (
    SELECT dim_sku.barcode, dim_sku.chrt_id, dim_sku.tech_size
    FROM core.dim_sku AS dim_sku
    WHERE dim_sku.nm_id = history.nm_id
      AND (
          dim_sku.tech_size = history.tech_size
          OR (
              history.tech_size = '-'
              AND dim_sku.tech_size = '0'
          )
      )
    ORDER BY dim_sku.barcode
    LIMIT 1
) AS sku ON TRUE
GROUP BY
    history.snapshot_date,
    history.nm_id,
    COALESCE(sku.tech_size, history.tech_size),
    history.warehouse_name;
