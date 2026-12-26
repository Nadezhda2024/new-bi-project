DROP TABLE IF EXISTS core.fct_stocks CASCADE;

CREATE TABLE core.fct_stocks (
    snapshot_date DATE NOT NULL,
    nm_id BIGINT,
    chrt_id BIGINT NOT NULL,
    barcode TEXT,
    tech_size TEXT,
    warehouse_id BIGINT NOT NULL,
    warehouse_name TEXT,
    region_name TEXT,
    stock_type TEXT,
    quantity INTEGER,
    in_way_to_client INTEGER,
    in_way_from_client INTEGER,
    PRIMARY KEY (chrt_id, warehouse_id, snapshot_date)
);

INSERT INTO core.fct_stocks (
    snapshot_date, nm_id, chrt_id, barcode, tech_size, warehouse_id, warehouse_name,
    region_name, stock_type, quantity, in_way_to_client, in_way_from_client
)
SELECT
    stocks.snapshot_date,
    stocks.nm_id,
    stocks.chrt_id,
    sku.barcode,
    sku.tech_size,
    stocks.warehouse_id,
    stocks.warehouse_name,
    stocks.region_name,
    stocks.stock_type,
    stocks.quantity,
    stocks.in_way_to_client,
    stocks.in_way_from_client
FROM staging.stocks AS stocks
LEFT JOIN LATERAL (
    SELECT barcode, tech_size
    FROM core.dim_sku
    WHERE chrt_id = stocks.chrt_id
    ORDER BY barcode
    LIMIT 1
) AS sku ON TRUE
ON CONFLICT (chrt_id, warehouse_id, snapshot_date) DO UPDATE SET
    nm_id = EXCLUDED.nm_id,
    barcode = EXCLUDED.barcode,
    tech_size = EXCLUDED.tech_size,
    warehouse_name = EXCLUDED.warehouse_name,
    region_name = EXCLUDED.region_name,
    stock_type = EXCLUDED.stock_type,
    quantity = EXCLUDED.quantity,
    in_way_to_client = EXCLUDED.in_way_to_client,
    in_way_from_client = EXCLUDED.in_way_from_client;
