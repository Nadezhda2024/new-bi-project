DROP TABLE IF EXISTS core.ozon_fct_stocks CASCADE;

CREATE TABLE core.ozon_fct_stocks (
    snapshot_date DATE NOT NULL,
    sku BIGINT NOT NULL,
    offer_id TEXT,
    warehouse_id BIGINT NOT NULL,
    warehouse_name TEXT,
    cluster_id BIGINT,
    cluster_name TEXT,
    available_stock_count INTEGER NOT NULL,
    valid_stock_count INTEGER NOT NULL,
    transit_stock_count INTEGER NOT NULL,
    return_from_customer_stock_count INTEGER NOT NULL,
    PRIMARY KEY (snapshot_date, sku, warehouse_id)
);

INSERT INTO core.ozon_fct_stocks (
    snapshot_date, sku, offer_id, warehouse_id, warehouse_name,
    cluster_id, cluster_name, available_stock_count, valid_stock_count,
    transit_stock_count, return_from_customer_stock_count
)
SELECT
    snapshot_date,
    sku,
    offer_id,
    warehouse_id,
    warehouse_name,
    cluster_id,
    cluster_name,
    available_stock_count,
    valid_stock_count,
    transit_stock_count,
    return_from_customer_stock_count
FROM staging.ozon_stocks
WHERE snapshot_date IS NOT NULL
  AND sku IS NOT NULL
  AND warehouse_id IS NOT NULL
  AND available_stock_count IS NOT NULL
  AND valid_stock_count IS NOT NULL
  AND transit_stock_count IS NOT NULL
  AND return_from_customer_stock_count IS NOT NULL;
