DROP TABLE IF EXISTS mart.ozon_fct_stocks_daily_sku CASCADE;

CREATE TABLE mart.ozon_fct_stocks_daily_sku (
    snapshot_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    warehouse_id BIGINT NOT NULL
        REFERENCES mart.ozon_dim_warehouses (warehouse_id),
    sku BIGINT NOT NULL
        REFERENCES mart.ozon_dim_cards (sku),
    available_stock_count BIGINT NOT NULL,
    valid_stock_count BIGINT NOT NULL,
    transit_stock_count BIGINT NOT NULL,
    return_from_customer_stock_count BIGINT NOT NULL,
    PRIMARY KEY (snapshot_date, warehouse_id, sku)
);

INSERT INTO mart.ozon_fct_stocks_daily_sku (
    snapshot_date, warehouse_id, sku, available_stock_count,
    valid_stock_count, transit_stock_count,
    return_from_customer_stock_count
)
SELECT
    snapshot_date,
    warehouse_id,
    sku,
    COALESCE(SUM(available_stock_count), 0),
    COALESCE(SUM(valid_stock_count), 0),
    COALESCE(SUM(transit_stock_count), 0),
    COALESCE(SUM(return_from_customer_stock_count), 0)
FROM core.ozon_fct_stocks
GROUP BY snapshot_date, warehouse_id, sku;
